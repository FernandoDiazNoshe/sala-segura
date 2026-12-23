package cl.salasegura;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.content.IntentFilter;
import android.content.pm.ServiceInfo;
import android.media.AudioDeviceCallback;
import android.media.AudioDeviceInfo;
import android.media.AudioManager;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;

import org.json.JSONArray;
import org.json.JSONObject;

import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * Vigila el celular del alumno durante la prueba, tambien con la pantalla
 * apagada y el telefono en el bolsillo.
 *
 * La regla es esta: cuando el alumno guarda el celular y la pantalla se apaga,
 * el servicio queda armado. A partir de ahi, encender o desbloquear la pantalla
 * es una alerta, porque el celular deberia estar guardado. Salir de la app con
 * la pantalla encendida tambien lo es.
 */
public class ServicioVigilancia extends Service {

    public interface Oyente { void cambio(String estadoJson); }
    public static Oyente oyente;
    public static boolean enMarcha = false;
    private static ServicioVigilancia instancia;

    /** La actividad avisa si está en pantalla, sin necesidad de enlazarse. */
    public static void avisarFrente(boolean alFrente) {
        ServicioVigilancia s = instancia;
        if (s != null) s.frente(alFrente);
    }

    private static final String CANAL = "vigilancia";
    private static final int AVISO = 1;
    private static final long LATIDO_MS = 10000;

    private final Handler reloj = new Handler(Looper.getMainLooper());
    private final ExecutorService hilos = Executors.newSingleThreadExecutor();

    private AudioManager audio;
    private PowerManager energia;
    private PowerManager.WakeLock despierto;
    private AudioDeviceCallback escuchaAudio;
    private BroadcastReceiver escuchaPantalla;

    private String base, sala, id, nombre;
    private boolean armado = false;      // el celular ya se guardo al menos una vez
    private boolean appAlFrente = true;
    private boolean rojo = false;
    private String motivo = "";
    private long hora = 0;
    private boolean audifonos = false, llamada = false;
    private final JSONArray eventos = new JSONArray();

    @Override
    public IBinder onBind(Intent intent) { return null; }

    @Override
    public void onCreate() {
        super.onCreate();
        instancia = this;
        audio = (AudioManager) getSystemService(Context.AUDIO_SERVICE);
        energia = (PowerManager) getSystemService(Context.POWER_SERVICE);
        crearCanal();
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        if (intent != null && "parar".equals(intent.getAction())) {
            pararse();
            return START_NOT_STICKY;
        }
        if (intent != null && intent.getStringExtra("sala") != null) {
            base = intent.getStringExtra("base");
            sala = intent.getStringExtra("sala");
            id = intent.getStringExtra("id");
            nombre = intent.getStringExtra("nombre");
        }
        if (sala == null || base == null) { stopSelf(); return START_NOT_STICKY; }

        arrancarEnPrimerPlano();
        if (!enMarcha) {
            enMarcha = true;
            tomarDespierto();
            registrarEscuchas();
            revisarAudio(false);
            hilos.execute(new Runnable() {
                @Override public void run() { inscribir(); }
            });
            reloj.postDelayed(latido, LATIDO_MS);
        }
        return START_STICKY;
    }

    private void arrancarEnPrimerPlano() {
        Intent abrir = new Intent(this, MainActivity.class);
        abrir.setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP);
        PendingIntent pi = PendingIntent.getActivity(this, 0, abrir,
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);

        Notification.Builder b = (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O)
                ? new Notification.Builder(this, CANAL)
                : new Notification.Builder(this);
        Notification aviso = b
                .setContentTitle("Sala Segura")
                .setContentText("Prueba en curso · sala " + (sala == null ? "" : sala))
                .setSmallIcon(R.drawable.ic_aviso)
                .setOngoing(true)
                .setContentIntent(pi)
                .build();

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(AVISO, aviso, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC);
        } else {
            startForeground(AVISO, aviso);
        }
    }

    /**
     * Con la pantalla apagada el telefono suspende la CPU y los Handler se
     * atrasan: el latido dejaba de salir y el profesor veia "Sin señal" aunque
     * el alumno estuviera ahi, quieto, con el celular en el bolsillo.
     *
     * Un servicio en primer plano NO mantiene despierto el procesador por si
     * solo; hay que pedirlo. Se suelta al terminar la prueba.
     */
    private void tomarDespierto() {
        if (energia == null || (despierto != null && despierto.isHeld())) return;
        try {
            despierto = energia.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "salasegura:vigilancia");
            despierto.setReferenceCounted(false);
            despierto.acquire(6 * 60 * 60 * 1000L);   // tope duro por si algo falla
        } catch (Throwable ignored) {}
    }

    private void soltarDespierto() {
        try {
            if (despierto != null && despierto.isHeld()) despierto.release();
        } catch (Throwable ignored) {}
        despierto = null;
    }

    private void crearCanal() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return;
        NotificationManager nm = (NotificationManager) getSystemService(Context.NOTIFICATION_SERVICE);
        if (nm == null || nm.getNotificationChannel(CANAL) != null) return;
        NotificationChannel c = new NotificationChannel(CANAL, "Vigilancia de la prueba",
                NotificationManager.IMPORTANCE_LOW);
        c.setDescription("Avisa que la prueba está en curso.");
        c.setShowBadge(false);
        nm.createNotificationChannel(c);
    }

    // ---------- escuchas ----------

    private void registrarEscuchas() {
        escuchaAudio = new AudioDeviceCallback() {
            @Override public void onAudioDevicesAdded(AudioDeviceInfo[] a) { revisarAudio(true); }
            @Override public void onAudioDevicesRemoved(AudioDeviceInfo[] a) { revisarAudio(true); }
        };
        audio.registerAudioDeviceCallback(escuchaAudio, reloj);

        IntentFilter f = new IntentFilter();
        f.addAction(Intent.ACTION_SCREEN_OFF);
        f.addAction(Intent.ACTION_SCREEN_ON);
        f.addAction(Intent.ACTION_USER_PRESENT);
        escuchaPantalla = new BroadcastReceiver() {
            @Override
            public void onReceive(Context ctx, Intent i) {
                String a = i.getAction();
                if (Intent.ACTION_SCREEN_OFF.equals(a)) {
                    // el celular quedo guardado: desde ahora vigilamos de verdad
                    armado = true;
                } else if (Intent.ACTION_USER_PRESENT.equals(a)) {
                    if (armado) marcar("desbloqueó el celular");
                } else if (Intent.ACTION_SCREEN_ON.equals(a)) {
                    if (armado) reloj.postDelayed(revisarPantalla, 6000);
                }
            }
        };
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(escuchaPantalla, f, Context.RECEIVER_NOT_EXPORTED);
        } else {
            registerReceiver(escuchaPantalla, f);
        }
    }

    /**
     * El profesor marco la alerta como revisada. Volvemos a verde, y asi el
     * proximo aviso cuenta como nuevo aunque sea por el mismo motivo.
     *
     * Sin esto, si el alumno salia de la app, el profesor lo revisaba y el
     * alumno volvia a salir, marcar() se cortaba sola en el filtro de repetidos
     * y el profesor no se enteraba nunca de la segunda vez.
     */
    private void revisarVisto(long visto) {
        if (!rojo || visto <= 0 || visto < hora) return;
        rojo = false;
        motivo = "";
        hora = 0;
        empujar();
        avisarALaPagina();
    }

    /** Para celulares sin bloqueo: si la pantalla sigue encendida, la esta usando. */
    private final Runnable revisarPantalla = new Runnable() {
        @Override
        public void run() {
            if (armado && energia != null && energia.isInteractive() && !rojo) {
                marcar("encendió la pantalla");
            }
        }
    };

    private void revisarAudio(boolean avisar) {
        boolean a = hayAudifonos();
        boolean l = hayLlamada();
        boolean cambio = (a != audifonos) || (l != llamada);
        audifonos = a; llamada = l;
        if (a) marcar("audífonos conectados");
        else if (l) marcar("llamada en curso");
        else if (cambio && avisar) empujar();
    }

    private boolean hayAudifonos() {
        AudioDeviceInfo[] salidas = audio.getDevices(AudioManager.GET_DEVICES_OUTPUTS);
        for (AudioDeviceInfo d : salidas) {
            int t = d.getType();
            if (t == AudioDeviceInfo.TYPE_WIRED_HEADSET
                    || t == AudioDeviceInfo.TYPE_WIRED_HEADPHONES
                    || t == AudioDeviceInfo.TYPE_BLUETOOTH_SCO
                    || t == AudioDeviceInfo.TYPE_BLUETOOTH_A2DP
                    || t == AudioDeviceInfo.TYPE_USB_HEADSET
                    || t == AudioDeviceInfo.TYPE_HEARING_AID) return true;
        }
        return false;
    }

    private boolean hayLlamada() {
        int m = audio.getMode();
        return m == AudioManager.MODE_IN_CALL || m == AudioManager.MODE_IN_COMMUNICATION;
    }

    /** Salir de la actividad con la pantalla encendida significa que el alumno
     *  se fue a otra aplicacion. */
    private void frente(boolean alFrente) {
        boolean seFue = appAlFrente && !alFrente;
        appAlFrente = alFrente;
        if (seFue && energia != null && energia.isInteractive()) {
            marcar("salió de la app");
        }
    }

    /**
     * Estar fuera de la app no es un instante: es una situacion que dura.
     *
     * Antes solo se miraba el salto de dentro a fuera. Si el profesor revisaba
     * la alerta y el alumno SEGUIA afuera, no se volvia a marcar nunca: habia
     * que entrar y salir otra vez, cosa que nadie que este copiando va a hacer.
     *
     * Los audifonos nunca tuvieron ese problema porque revisarAudio() los mira
     * enteros en cada latido, no solo cuando cambian. Esto hace lo mismo con la
     * app: mientras siga afuera con la pantalla encendida, se marca.
     *
     * Se usa el mismo texto que frente() a proposito: asi marcar() lo trata
     * como el mismo motivo y no repite la alerta mientras siga en rojo, pero
     * vuelve a marcar en cuanto el profesor la da por vista.
     *
     * La pantalla apagada no cuenta: ahi la app tampoco esta al frente, pero es
     * el celular guardado en el bolsillo, que es justo lo que queremos.
     */
    private void revisarFuera() {
        if (appAlFrente) return;
        if (energia == null || !energia.isInteractive()) return;
        marcar("salió de la app");
    }

    // ---------- estado ----------

    private void marcar(String porQue) {
        if (rojo && porQue.equals(motivo)) return;
        rojo = true; motivo = porQue; hora = System.currentTimeMillis();
        try {
            JSONObject e = new JSONObject();
            e.put("m", porQue);
            e.put("t", hora);
            eventos.put(e);
            while (eventos.length() > 12) eventos.remove(0);
        } catch (Throwable ignored) {}
        empujar();
        avisarALaPagina();
    }

    private void empujar() {
        hilos.execute(new Runnable() {
            @Override
            public void run() {
                try {
                    JSONObject o = new JSONObject();
                    o.put("latido", System.currentTimeMillis());
                    o.put("rojo", rojo);
                    o.put("motivo", motivo);
                    o.put("hora", hora);
                    o.put("audifonos", audifonos);
                    o.put("llamada", llamada);
                    o.put("eventos", eventos);
                    Red.pedir("PATCH", Red.ruta(base, "salas/" + sala + "/alumnos/" + id), o.toString());
                } catch (Throwable ignored) {}
            }
        });
    }

    private void inscribir() {
        try {
            JSONObject o = new JSONObject();
            o.put("nombre", nombre);
            o.put("latido", System.currentTimeMillis());
            o.put("rojo", false);
            o.put("motivo", "");
            o.put("termino", false);
            o.put("liberado", false);
            Red.pedir("PUT", Red.ruta(base, "salas/" + sala + "/alumnos/" + id), o.toString());
        } catch (Throwable ignored) {}
    }

    /** Cada latido avisa que sigue ahi y mira si el profesor ya lo libero. */
    private final Runnable latido = new Runnable() {
        @Override
        public void run() {
            hilos.execute(new Runnable() {
                @Override
                public void run() {
                    revisarAudio(false);
                    revisarFuera();
                    empujar();
                    Red.Respuesta r = Red.pedir("GET",
                            Red.ruta(base, "salas/" + sala + "/alumnos/" + id), null);
                    if (r.bien() && r.texto != null && !r.texto.isEmpty() && !"null".equals(r.texto)) {
                        try {
                            JSONObject o = new JSONObject(r.texto);
                            if (o.optBoolean("liberado", false)) {
                                reloj.post(new Runnable() {
                                    @Override public void run() { pararse(); }
                                });
                                return;
                            }
                            revisarVisto(o.optLong("visto", 0));
                        } catch (Throwable ignored) {}
                    }

                    // La sala puede haber terminado sin que a este alumno le
                    // hayan puesto "liberado": el profesor cierra desde su lista
                    // y esa lista puede ir atrasada.
                    Red.Respuesta rs = Red.pedir("GET",
                            Red.ruta(base, "salas/" + sala + "/estado"), null);
                    if (rs.bien() && rs.texto != null && rs.texto.contains("fin")) {
                        reloj.post(new Runnable() {
                            @Override public void run() { pararse(); }
                        });
                        return;
                    }
                    if (enMarcha) reloj.postDelayed(latido, LATIDO_MS);
                }
            });
        }
    };

    private void avisarALaPagina() {
        final Oyente o = oyente;
        if (o == null) return;
        try {
            JSONObject e = new JSONObject();
            e.put("rojo", rojo);
            e.put("motivo", motivo);
            e.put("audifonos", audifonos);
            e.put("llamada", llamada);
            e.put("vigilando", enMarcha);
            o.cambio(e.toString());
        } catch (Throwable ignored) {}
    }

    private void pararse() {
        enMarcha = false;
        soltarDespierto();
        avisarALaPagina();
        stopForeground(true);
        stopSelf();
    }

    @Override
    public void onDestroy() {
        enMarcha = false;
        soltarDespierto();
        if (instancia == this) instancia = null;
        reloj.removeCallbacksAndMessages(null);
        try { if (escuchaAudio != null) audio.unregisterAudioDeviceCallback(escuchaAudio); } catch (Throwable ignored) {}
        try { if (escuchaPantalla != null) unregisterReceiver(escuchaPantalla); } catch (Throwable ignored) {}
        hilos.shutdownNow();
        super.onDestroy();
    }
}
