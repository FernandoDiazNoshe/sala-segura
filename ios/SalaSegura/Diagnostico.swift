import UIKit

/// La pantalla que se mira durante la prueba. Lista las seis pruebas y las va
/// marcando sola, para no tener que interpretar registros en vivo.
/// Se abre agitando el telefono o con el boton "diag" de abajo a la izquierda.
final class Diagnostico: UIViewController {

    // ---------- lo que van marcando las demas clases ----------

    static var arranque: Date?
    static var paginaCargo = false
    static var vioAudifonos = false
    static var vioSinAudifonos = false
    static var vioLlamada = false
    static var enlaceLlego = false
    static var ultimaRespuestaFirebase = 0

    private let texto = UITextView()
    private var reloj: Timer?

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Diagnóstico"
        view.backgroundColor = .systemBackground

        navigationItem.rightBarButtonItem = UIBarButtonItem(
            title: "Cerrar", style: .done, target: self, action: #selector(cerrar))
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            title: "Copiar", style: .plain, target: self, action: #selector(copiar))

        texto.isEditable = false
        texto.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        texto.alwaysBounceVertical = true
        texto.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(texto)
        NSLayoutConstraint.activate([
            texto.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            texto.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            texto.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 10),
            texto.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -10)
        ])

        pintar()
        reloj = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.pintar()
        }
    }

    deinit { reloj?.invalidate() }

    @objc private func cerrar() { dismiss(animated: true) }

    @objc private func copiar() {
        UIPasteboard.general.string = informe()
        let a = UIAlertController(title: "Copiado",
                                  message: "Pégalo en WhatsApp y mándaselo a Fernando.",
                                  preferredStyle: .alert)
        a.addAction(UIAlertAction(title: "Listo", style: .default))
        present(a, animated: true)
    }

    private func pintar() {
        let arriba = texto.contentOffset
        texto.text = informe()
        texto.contentOffset = arriba
    }

    // ---------- el informe ----------

    private func informe() -> String {
        let v = Vigilancia.compartida
        var l: [String] = []

        l.append("SALA SEGURA · iOS")
        l.append(aparato())
        l.append("")
        l.append("LAS SEIS PRUEBAS")
        l.append(prueba(1, "Abre y carga la interfaz", Diagnostico.paginaCargo))
        l.append(prueba(2, "Detecta audífonos",
                        Diagnostico.vioAudifonos && Diagnostico.vioSinAudifonos,
                        detalle: faltaAudifonos()))
        l.append(prueba(3, "Detecta llamada en curso", Diagnostico.vioLlamada))
        l.append(prueba(4, "El QR abre la app", Diagnostico.enlaceLlego))
        l.append(prueba(5, "Firebase responde",
                        (200...299).contains(Diagnostico.ultimaRespuestaFirebase)
                            || (200...299).contains(v.ultimoCodigoFirebase),
                        detalle: "código \(max(Diagnostico.ultimaRespuestaFirebase, v.ultimoCodigoFirebase))"))
        l.append(prueba(6, "Sigue viva con la pantalla bloqueada",
                        v.tocoFondoBloqueado && v.latidosEnFondo >= 2 && v.mayorHuecoEnFondo < 30,
                        detalle: pruebaSeis(v)))
        l.append("")

        l.append("AHORA MISMO")
        l.append("  vigilando ......... \(si(v.enMarcha))")
        l.append("  armado ............ \(si(v.armado))")
        l.append("  rojo .............. \(si(v.rojo))\(v.motivo.isEmpty ? "" : " · \(v.motivo)")")
        l.append("  audífonos ......... \(si(v.audifonos))")
        l.append("  en llamada ........ \(si(v.llamada))")
        l.append("  salida de audio ... \(Audio.descripcion())")
        l.append("  brillo ............ \(String(format: "%.2f", UIScreen.main.brightness))")
        l.append("")

        l.append("EL EXPERIMENTO")
        l.append("  latidos totales ... \(v.latidos)")
        l.append("  latidos al fondo .. \(v.latidosEnFondo)")
        l.append("  mayor hueco ....... \(String(format: "%.1f s", v.mayorHuecoEnFondo))")
        l.append("  tiempo al fondo ... \(String(format: "%.0f s", v.segundosEnFondo))")
        l.append("  esperado .......... un latido cada 10 s")
        l.append("")

        l.append("BITÁCORA (lo que fue pasando)")
        if v.bitacora.isEmpty {
            l.append("  todavía nada")
        } else {
            let formato = DateFormatter()
            formato.dateFormat = "HH:mm:ss"
            for (cuando, que) in v.bitacora.suffix(80) {
                l.append("  \(formato.string(from: cuando))  \(que)")
            }
        }
        return l.joined(separator: "\n")
    }

    private func faltaAudifonos() -> String? {
        if !Diagnostico.vioAudifonos { return "falta conectarlos" }
        if !Diagnostico.vioSinAudifonos { return "falta desconectarlos" }
        return nil
    }

    private func pruebaSeis(_ v: Vigilancia) -> String? {
        if !v.enMarcha { return "primero entra a una sala y empieza la prueba" }
        if !v.tocoFondoBloqueado { return "falta bloquear la pantalla" }
        if v.latidosEnFondo < 2 { return "bloquéala 30 segundos al menos" }
        if v.mayorHuecoEnFondo >= 30 {
            return "se durmió · hueco de \(String(format: "%.0f s", v.mayorHuecoEnFondo))"
        }
        return "aguantó"
    }

    private func prueba(_ n: Int, _ nombre: String, _ paso: Bool, detalle: String? = nil) -> String {
        let marca = paso ? "[ OK ]" : "[    ]"
        var linea = "  \(marca) \(n). \(nombre)"
        if let d = detalle, !d.isEmpty { linea += "\n         → \(d)" }
        return linea
    }

    private func si(_ b: Bool) -> String { b ? "sí" : "no" }

    private func aparato() -> String {
        let d = UIDevice.current
        var minutos = ""
        if let a = Diagnostico.arranque {
            minutos = String(format: " · abierta hace %.0f min", Date().timeIntervalSince(a) / 60)
        }
        return "\(d.model) · iOS \(d.systemVersion)\(minutos)"
    }
}
