import AVFoundation
import Foundation
import UIKit

/// Vigila el celular del alumno durante la prueba. Espejo de
/// ServicioVigilancia.java, con la misma regla de "armado":
///
/// cuando el alumno guarda el celular y la pantalla se apaga, el vigilante
/// queda armado. A partir de ahi, desbloquear es una alerta, porque el celular
/// deberia estar guardado.
///
/// La diferencia grande con Android: aqui no existe un servicio en primer
/// plano. Lo unico que mantiene viva una app con la pantalla bloqueada es el
/// modo de audio en segundo plano, reproduciendo silencio. Eso es justamente
/// lo que venimos a comprobar, asi que todo lo que pasa queda anotado en la
/// bitacora para poder leerlo despues.
final class Vigilancia {

    static let compartida = Vigilancia()

    // ---------- estado, igual que en Android ----------

    private(set) var enMarcha = false
    private(set) var armado = false
    private(set) var rojo = false
    private(set) var motivo = ""
    private(set) var hora: Double = 0
    private(set) var audifonos = false
    private(set) var llamada = false
    private var eventos: [[String: Any]] = []

    private var base = "", sala = "", id = "", nombre = ""

    /// Lo escucha VistaWeb para avisarle a la pagina.
    var alCambiar: (([String: Any]) -> Void)?

    // ---------- medicion del experimento ----------

    private(set) var bitacora: [(Date, String)] = []
    private(set) var latidos = 0
    private(set) var latidosEnFondo = 0
    private(set) var mayorHuecoEnFondo: Double = 0
    private(set) var ultimoCodigoFirebase = 0
    private var ultimoLatido = Date()
    private var entroAlFondo: Date?
    private(set) var segundosEnFondo: Double = 0
    private(set) var tocoFondoBloqueado = false

    // ---------- piezas ----------

    private let cola = DispatchQueue(label: "cl.salasegura.vigilancia")
    private var reloj: DispatchSourceTimer?
    private var sonido: AVAudioPlayer?
    private var faena: UIBackgroundTaskIdentifier = .invalid
    private let latidoSegundos: Double = 10

    private init() {}

    // ---------- arranque y parada ----------

    func iniciar(base: String, sala: String, id: String, nombre: String) {
        self.base = base; self.sala = sala; self.id = id; self.nombre = nombre
        guard !enMarcha else { anotar("iniciar (ya estaba en marcha)"); return }

        enMarcha = true
        anotar("vigilancia iniciada · sala \(sala)")

        escuchar()
        arrancarSilencio()
        revisarAudio(avisar: false)
        Llamadas.compartido.despertar()

        cola.async { [weak self] in self?.inscribir() }
        programarLatido()
        avisarALaPagina()
    }

    func parar() {
        guard enMarcha else { return }
        enMarcha = false
        anotar("vigilancia detenida")
        reloj?.cancel(); reloj = nil
        pararSilencio()
        NotificationCenter.default.removeObserver(self)
        soltarFaena()
        avisarALaPagina()
    }

    // ---------- el experimento: audio silencioso ----------

    private func arrancarSilencio() {
        do {
            let sesion = AVAudioSession.sharedInstance()
            try sesion.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try sesion.setActive(true)

            let s = try AVAudioPlayer(data: Vigilancia.wavSilencioso())
            sonido = s
            s.numberOfLoops = -1
            s.volume = 1.0
            s.prepareToPlay()
            let partio = s.play()
            anotar(partio ? "silencio en marcha (modo audio de fondo)"
                          : "el silencio NO partio")
        } catch {
            anotar("fallo el audio de fondo: \(error.localizedDescription)")
        }
    }

    private func pararSilencio() {
        sonido?.stop(); sonido = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    /// Un WAV de un segundo de silencio, armado a mano para no cargar ningun
    /// archivo de sonido al proyecto.
    private static func wavSilencioso(segundos: Double = 1) throws -> Data {
        let frecuencia = 44100, canales = 2, bits = 16
        let muestras = Int(Double(frecuencia) * segundos)
        let bytesDatos = muestras * canales * bits / 8

        var d = Data()
        func texto(_ s: String) { d.append(contentsOf: Array(s.utf8)) }
        func u32(_ v: Int) { withUnsafeBytes(of: UInt32(v).littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: Int) { withUnsafeBytes(of: UInt16(v).littleEndian) { d.append(contentsOf: $0) } }

        texto("RIFF"); u32(36 + bytesDatos); texto("WAVE")
        texto("fmt "); u32(16); u16(1); u16(canales)
        u32(frecuencia); u32(frecuencia * canales * bits / 8)
        u16(canales * bits / 8); u16(bits)
        texto("data"); u32(bytesDatos)
        d.append(Data(count: bytesDatos))
        return d
    }

    // ---------- escuchas ----------

    private func escuchar() {
        let c = NotificationCenter.default

        c.addObserver(self, selector: #selector(seFueAlFondo),
                      name: UIApplication.didEnterBackgroundNotification, object: nil)
        c.addObserver(self, selector: #selector(volvioAlFrente),
                      name: UIApplication.willEnterForegroundNotification, object: nil)
        c.addObserver(self, selector: #selector(quedoActiva),
                      name: UIApplication.didBecomeActiveNotification, object: nil)
        c.addObserver(self, selector: #selector(seBloqueo),
                      name: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil)
        c.addObserver(self, selector: #selector(seDesbloqueo),
                      name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
        c.addObserver(self, selector: #selector(cambioLaRuta(_:)),
                      name: AVAudioSession.routeChangeNotification, object: nil)
        c.addObserver(self, selector: #selector(interrumpieron(_:)),
                      name: AVAudioSession.interruptionNotification, object: nil)

        Llamadas.compartido.alCambiar = { [weak self] _ in
            self?.revisarAudio(avisar: true)
        }
    }

    // ---------- lo que pasa en el telefono ----------

    @objc private func seFueAlFondo() {
        entroAlFondo = Date()
        tomarFaena()
        let brillo = UIScreen.main.brightness
        anotar(String(format: "se fue al fondo · brillo %.2f · datos protegidos %@",
                      brillo,
                      UIApplication.shared.isProtectedDataAvailable ? "si" : "no"))

        // iOS no distingue "bloqueo la pantalla" de "se fue a otra app". El
        // brillo en cero es la mejor pista que tenemos sin APIs privadas; la
        // anotamos para comprobar en la prueba si de verdad sirve.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
            guard let yo = self, yo.enMarcha,
                  UIApplication.shared.applicationState == .background else { return }
            let b = UIScreen.main.brightness
            if b <= 0.001 {
                yo.tocoFondoBloqueado = true
                if !yo.armado { yo.armado = true; yo.anotar("armado (pantalla apagada)") }
            } else {
                yo.anotar(String(format: "sigue al fondo con brillo %.2f → otra app", b))
                if yo.armado { yo.marcar("salió de la app") }
            }
        }
    }

    @objc private func volvioAlFrente() {
        if let d = entroAlFondo { segundosEnFondo += Date().timeIntervalSince(d); entroAlFondo = nil }
        anotar("volvio al frente")
        soltarFaena()
    }

    @objc private func quedoActiva() {
        anotar("quedo activa")
        if armado && enMarcha { marcar("desbloqueó el celular") }
    }

    @objc private func seBloqueo() {
        tocoFondoBloqueado = true
        anotar("datos protegidos NO disponibles → se bloqueo")
        if !armado { armado = true; anotar("armado (bloqueo con clave)") }
    }

    @objc private func seDesbloqueo() {
        anotar("datos protegidos disponibles → se desbloqueo")
        if armado && enMarcha { marcar("desbloqueó el celular") }
    }

    @objc private func cambioLaRuta(_ aviso: Notification) {
        anotar("cambio la salida de audio → \(Audio.descripcion())")
        revisarAudio(avisar: true)
    }

    @objc private func interrumpieron(_ aviso: Notification) {
        guard let info = aviso.userInfo,
              let crudo = info[AVAudioSessionInterruptionTypeKey] as? UInt,
              let tipo = AVAudioSession.InterruptionType(rawValue: crudo) else { return }
        if tipo == .began {
            anotar("audio interrumpido")
        } else {
            anotar("audio reanudado")
            try? AVAudioSession.sharedInstance().setActive(true)
            sonido?.play()
        }
        revisarAudio(avisar: true)
    }

    // ---------- audio y llamadas ----------

    private func revisarAudio(avisar: Bool) {
        let a = Audio.hayAudifonos()
        let l = Llamadas.compartido.refrescar()

        // Marcas para la pantalla de diagnostico.
        if a { Diagnostico.vioAudifonos = true } else { Diagnostico.vioSinAudifonos = true }
        if l { Diagnostico.vioLlamada = true }

        let cambio = (a != audifonos) || (l != llamada)
        audifonos = a; llamada = l

        if a { marcar("audífonos conectados") }
        else if l { marcar("llamada en curso") }
        else if cambio && avisar { empujar() }
    }

    // ---------- estado ----------

    private func marcar(_ porQue: String) {
        if rojo && porQue == motivo { return }
        rojo = true
        motivo = porQue
        hora = Date().timeIntervalSince1970 * 1000
        eventos.append(["m": porQue, "t": hora])
        while eventos.count > 12 { eventos.removeFirst() }
        anotar("ROJO · \(porQue)")
        empujar()
        avisarALaPagina()
    }

    private func empujar() {
        let o: [String: Any] = [
            "latido": Date().timeIntervalSince1970 * 1000,
            "rojo": rojo,
            "motivo": motivo,
            "hora": hora,
            "audifonos": audifonos,
            "llamada": llamada,
            "eventos": eventos
        ]
        let destino = Red.ruta(base, "salas/\(sala)/alumnos/\(id)")
        cola.async { [weak self] in
            guard let cuerpo = Vigilancia.comoJson(o) else { return }
            let r = Red.pedir("PATCH", destino, cuerpo)
            self?.ultimoCodigoFirebase = r.codigo
        }
    }

    private func inscribir() {
        let o: [String: Any] = [
            "nombre": nombre,
            "latido": Date().timeIntervalSince1970 * 1000,
            "rojo": false,
            "motivo": "",
            "termino": false,
            "liberado": false
        ]
        guard let cuerpo = Vigilancia.comoJson(o) else { return }
        let r = Red.pedir("PUT", Red.ruta(base, "salas/\(sala)/alumnos/\(id)"), cuerpo)
        ultimoCodigoFirebase = r.codigo
        anotar("inscrito en la sala · respuesta \(r.codigo)")
    }

    // ---------- el latido ----------

    private func programarLatido() {
        let t = DispatchSource.makeTimerSource(queue: cola)
        t.schedule(deadline: .now() + latidoSegundos, repeating: latidoSegundos, leeway: .seconds(2))
        t.setEventHandler { [weak self] in self?.latir() }
        reloj = t
        t.resume()
    }

    private func latir() {
        guard enMarcha else { return }
        let ahora = Date()
        let hueco = ahora.timeIntervalSince(ultimoLatido)
        ultimoLatido = ahora
        latidos += 1

        let alFondo = entroAlFondo != nil
        if alFondo {
            latidosEnFondo += 1
            if hueco > mayorHuecoEnFondo { mayorHuecoEnFondo = hueco }
        }

        DispatchQueue.main.async { [weak self] in self?.revisarAudio(avisar: false) }
        empujar()

        let r = Red.pedir("GET", Red.ruta(base, "salas/\(sala)/alumnos/\(id)"), nil)
        ultimoCodigoFirebase = r.codigo
        if r.bien, !r.texto.isEmpty, r.texto != "null",
           let d = r.texto.data(using: .utf8),
           let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] {

            if (o["liberado"] as? Bool) == true {
                anotar("el profesor me liberó")
                DispatchQueue.main.async { [weak self] in self?.parar() }
                return
            }
            revisarVisto((o["visto"] as? Double) ?? 0)
        }

        // La sala puede haber terminado sin que a este alumno le hayan puesto
        // "liberado": el profesor cierra desde su lista y esa lista puede ir
        // atrasada.
        let rs = Red.pedir("GET", Red.ruta(base, "salas/\(sala)/estado"), nil)
        if rs.bien, rs.texto.contains("fin") {
            anotar("la sala terminó")
            DispatchQueue.main.async { [weak self] in self?.parar() }
        }
    }

    /// El profesor marco la alerta como revisada. Volvemos a verde, y asi el
    /// proximo aviso cuenta como nuevo aunque sea por el mismo motivo.
    ///
    /// Sin esto, si el alumno salia de la app, el profesor lo revisaba y el
    /// alumno volvia a salir, marcar() se cortaba sola en el filtro de
    /// repetidos y el profesor no se enteraba de la segunda vez.
    private func revisarVisto(_ visto: Double) {
        guard rojo, visto > 0, visto >= hora else { return }
        rojo = false
        motivo = ""
        hora = 0
        anotar("el profesor revisó la alerta · vuelvo a verde")
        empujar()
        avisarALaPagina()
    }

    // ---------- avisos a la pagina ----------

    private func avisarALaPagina() {
        let e: [String: Any] = [
            "rojo": rojo,
            "motivo": motivo,
            "audifonos": audifonos,
            "llamada": llamada,
            "vigilando": enMarcha
        ]
        DispatchQueue.main.async { [weak self] in self?.alCambiar?(e) }
    }

    // ---------- auxiliares ----------

    private func tomarFaena() {
        guard faena == .invalid else { return }
        faena = UIApplication.shared.beginBackgroundTask(withName: "latido") { [weak self] in
            self?.soltarFaena()
        }
    }

    private func soltarFaena() {
        guard faena != .invalid else { return }
        UIApplication.shared.endBackgroundTask(faena)
        faena = .invalid
    }

    func anotar(_ texto: String) {
        let linea = (Date(), texto)
        DispatchQueue.main.async { [weak self] in
            guard let yo = self else { return }
            yo.bitacora.append(linea)
            while yo.bitacora.count > 200 { yo.bitacora.removeFirst() }
            NotificationCenter.default.post(name: .bitacoraCrecio, object: nil)
        }
    }

    static func comoJson(_ o: [String: Any]) -> String? {
        guard let d = try? JSONSerialization.data(withJSONObject: o, options: []) else { return nil }
        return String(data: d, encoding: .utf8)
    }
}

extension Notification.Name {
    static let bitacoraCrecio = Notification.Name("cl.salasegura.bitacora")
}
