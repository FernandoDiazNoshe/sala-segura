package cl.salasegura;

import android.Manifest;
import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageManager;
import android.media.AudioDeviceInfo;
import android.media.AudioManager;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.view.WindowManager;
import android.webkit.JavascriptInterface;
import android.webkit.ValueCallback;
import android.webkit.WebChromeClient;
import android.webkit.WebView;
import android.webkit.WebViewClient;

import org.json.JSONObject;

import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

/**
 * La interfaz vive en assets/index.html dentro de un WebView.
 * Esta clase aporta lo que una pagina no puede: lanzar el servicio que vigila
 * con la pantalla apagada, leer el estado del audio y hacer las peticiones de
 * red, para no depender de CORS desde file://.
 */
public class MainActivity extends Activity {

    private WebView web;
    private AudioManager audio;
    private Vibrator vibrador;
    private SharedPreferences prefs;
    private final ExecutorService hilos = Executors.newFixedThreadPool(4);
    private boolean paginaLista = false;
    private String enlacePendiente = null;

    /** El WebView entrega aqui el archivo que el profesor elige para la lista del curso. */
    private ValueCallback<Uri[]> esperandoArchivo = null;
    private static final int PIDO_ARCHIVO = 7301;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        prefs = getSharedPreferences("salasegura", Context.MODE_PRIVATE);
        audio = (AudioManager) getSystemService(Context.AUDIO_SERVICE);
        vibrador = (Vibrator) getSystemService(Context.VIBRATOR_SERVICE);

        web = new WebView(this);
        web.getSettings().setJavaScriptEnabled(true);
        web.getSettings().setDomStorageEnabled(true);
        web.setWebViewClient(new WebViewClient() {
            @Override
            public void onPageFinished(WebView view, String url) {
                paginaLista = true;
                if (enlacePendiente != null) {
                    aJs("window.nativoEnlace(" + comoTexto(enlacePendiente) + ")");
                    enlacePendiente = null;
                }
            }
        });
        /*
         * Sin un WebChromeClient con onShowFileChooser, un <input type="file">
         * dentro de un WebView no hace NADA al tocarlo: no abre el selector ni
         * da error. Por eso el boton de subir la lista del curso parecia muerto.
         */
        web.setWebChromeClient(new WebChromeClient() {
            @Override
            public boolean onShowFileChooser(WebView vista,
                                             ValueCallback<Uri[]> respuesta,
                                             FileChooserParams params) {
                if (esperandoArchivo != null) esperandoArchivo.onReceiveValue(null);
                esperandoArchivo = respuesta;
                try {
                    Intent elegir = new Intent(Intent.ACTION_GET_CONTENT);
                    elegir.addCategory(Intent.CATEGORY_OPENABLE);
                    // Muchos exploradores de archivos ignoran un filtro por
                    // extension y dejan la lista vacia; mejor mostrar todo y
                    // que la pagina avise si el archivo no servia.
                    elegir.setType("*/*");
                    startActivityForResult(
                            Intent.createChooser(elegir, "Elige la lista del curso"),
                            PIDO_ARCHIVO);
                    return true;
                } catch (Throwable t) {
                    esperandoArchivo = null;
                    respuesta.onReceiveValue(null);
                    return false;
                }
            }
        });
        web.addJavascriptInterface(new Puente(), "Nativo");
        setContentView(web);

        ServicioVigilancia.oyente = new ServicioVigilancia.Oyente() {
            @Override
            public void cambio(String estadoJson) {
                aJs("window.nativoEstado && window.nativoEstado(" + estadoJson + ")");
            }
        };

        pedirPermisoAvisos();
        leerEnlace(getIntent());
        web.loadUrl("file:///android_asset/index.html");
    }

    private void pedirPermisoAvisos() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return;
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, 7);
        }
    }

    @Override
    protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        leerEnlace(intent);
        if (paginaLista && enlacePendiente != null) {
            aJs("window.nativoEnlace(" + comoTexto(enlacePendiente) + ")");
            enlacePendiente = null;
        }
    }

    private void leerEnlace(Intent intent) {
        if (intent == null) return;
        Uri u = intent.getData();
        if (u != null && "salasegura".equals(u.getScheme())) enlacePendiente = u.toString();
    }

    @Override
    protected void onActivityResult(int codigo, int resultado, Intent datos) {
        super.onActivityResult(codigo, resultado, datos);
        if (codigo != PIDO_ARCHIVO) return;
        ValueCallback<Uri[]> respuesta = esperandoArchivo;
        esperandoArchivo = null;
        if (respuesta == null) return;
        Uri elegido = (resultado == Activity.RESULT_OK && datos != null) ? datos.getData() : null;
        // Hay que contestar siempre, incluso si cancelo: si no, el WebView deja
        // el input bloqueado y no se puede volver a intentar.
        respuesta.onReceiveValue(elegido == null ? null : new Uri[]{ elegido });
    }

    @Override
    protected void onPause() {
        super.onPause();
        ServicioVigilancia.avisarFrente(false);
    }

    @Override
    protected void onResume() {
        super.onResume();
        ServicioVigilancia.avisarFrente(true);
        aJs("window.nativoDespierta && window.nativoDespierta()");
    }

    @Override
    protected void onDestroy() {
        ServicioVigilancia.oyente = null;
        hilos.shutdownNow();
        super.onDestroy();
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

    private void aJs(final String codigo) {
        if (web == null) return;
        web.post(new Runnable() {
            @Override
            public void run() {
                try { web.evaluateJavascript(codigo, null); } catch (Throwable ignored) {}
            }
        });
    }

    private static String comoTexto(String s) {
        return JSONObject.quote(s == null ? "" : s);
    }

    public class Puente {

        @JavascriptInterface
        public boolean audifonos() { return hayAudifonos(); }

        @JavascriptInterface
        public boolean llamada() { return hayLlamada(); }

        @JavascriptInterface
        public boolean vigilando() { return ServicioVigilancia.enMarcha; }

        @JavascriptInterface
        public String leer(String clave) { return prefs.getString(clave, ""); }

        @JavascriptInterface
        public void guardar(String clave, String valor) {
            prefs.edit().putString(clave, valor == null ? "" : valor.trim()).apply();
        }

        @JavascriptInterface
        public void vibrar(int ms) {
            if (vibrador == null || !vibrador.hasVibrator()) return;
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                    vibrador.vibrate(VibrationEffect.createOneShot(ms, VibrationEffect.DEFAULT_AMPLITUDE));
                } else {
                    vibrador.vibrate(ms);
                }
            } catch (Throwable ignored) {}
        }

        /** Solo el profesor mantiene la pantalla encendida mientras vigila. */
        @JavascriptInterface
        public void pantallaViva(final boolean viva) {
            runOnUiThread(new Runnable() {
                @Override
                public void run() {
                    if (viva) getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                    else getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                }
            });
        }

        @JavascriptInterface
        public void iniciarVigilancia(String base, String sala, String id, String nombre) {
            Intent i = new Intent(MainActivity.this, ServicioVigilancia.class);
            i.putExtra("base", base);
            i.putExtra("sala", sala);
            i.putExtra("id", id);
            i.putExtra("nombre", nombre);
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(i);
            else startService(i);
        }

        @JavascriptInterface
        public void detenerVigilancia() {
            Intent i = new Intent(MainActivity.this, ServicioVigilancia.class);
            i.setAction("parar");
            try { startService(i); } catch (Throwable ignored) {}
        }

        /** Peticion de red sin bloquear la pagina; responde por window.nativoRespuesta. */
        @JavascriptInterface
        public void pedir(final int id, final String metodo, final String url, final String cuerpo) {
            hilos.execute(new Runnable() {
                @Override
                public void run() {
                    Red.Respuesta r = Red.pedir(metodo, url, cuerpo);
                    aJs("window.nativoRespuesta && window.nativoRespuesta("
                            + id + "," + r.codigo + "," + comoTexto(r.texto) + ")");
                }
            });
        }
    }
}
