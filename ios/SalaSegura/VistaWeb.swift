import UIKit
import WebKit

/// Equivale a MainActivity.java: monta el WebView, enchufa el puente y
/// reparte los avisos que llegan desde Swift hacia la pagina.
final class VistaWeb: UIViewController, WKNavigationDelegate, WKUIDelegate {

    private var web: WKWebView!
    private let puente = Nativo()
    private var paginaLista = false
    private var enlacePendiente: String?

    // ---------- montaje ----------

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = colorDeFondo()

        let ajustes = WKWebViewConfiguration()
        ajustes.allowsInlineMediaPlayback = true
        ajustes.mediaTypesRequiringUserActionForPlayback = []

        let contenido = WKUserContentController()
        contenido.addUserScript(WKUserScript(source: puente.guion(),
                                             injectionTime: .atDocumentStart,
                                             forMainFrameOnly: true))
        contenido.add(puente, name: Nativo.canal)
        ajustes.userContentController = contenido

        web = WKWebView(frame: .zero, configuration: ajustes)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.scrollView.bounces = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.backgroundColor = colorDeFondo()
        web.isOpaque = false
        web.translatesAutoresizingMaskIntoConstraints = false
        if #available(iOS 16.4, *) { web.isInspectable = true }
        view.addSubview(web)

        let guia = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            web.topAnchor.constraint(equalTo: guia.topAnchor),
            web.bottomAnchor.constraint(equalTo: guia.bottomAnchor),
            web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            web.trailingAnchor.constraint(equalTo: view.trailingAnchor)
        ])

        puente.aJs = { [weak self] js in self?.aJs(js) }
        Vigilancia.compartida.alCambiar = { [weak self] estado in
            guard let json = Vigilancia.comoJson(estado) else { return }
            self?.aJs("window.nativoEstado && window.nativoEstado(\(json))")
        }

        ponerBotonDiagnostico()
        cargar()

        NotificationCenter.default.addObserver(
            self, selector: #selector(volvio),
            name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    private func cargar() {
        guard let carpeta = Bundle.main.url(forResource: "assets", withExtension: nil),
              FileManager.default.fileExists(atPath: carpeta.appendingPathComponent("index.html").path)
        else {
            mostrarFalta()
            return
        }
        let pagina = carpeta.appendingPathComponent("index.html")
        web.loadFileURL(pagina, allowingReadAccessTo: carpeta)
        Vigilancia.compartida.anotar("cargando \(pagina.lastPathComponent)")
    }

    /// Si la carpeta web no entro al paquete, mejor decirlo con todas sus
    /// letras que mostrar una pantalla blanca sin explicacion.
    private func mostrarFalta() {
        Vigilancia.compartida.anotar("FALTA assets/index.html en el paquete")
        let t = UILabel()
        t.text = "Falta assets/index.html dentro de la app.\n\n"
            + "En Xcode: revisa que la carpeta azul \"assets\" este en "
            + "Build Phases → Copy Bundle Resources."
        t.numberOfLines = 0
        t.textAlignment = .center
        t.font = .systemFont(ofSize: 15)
        t.textColor = .label
        t.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(t)
        NSLayoutConstraint.activate([
            t.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            t.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 28),
            t.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -28)
        ])
    }

    private func colorDeFondo() -> UIColor {
        let tema = UserDefaults.standard.string(forKey: "ss.tema") ?? ""
        if tema == "oscuro" { return UIColor(red: 0.043, green: 0.051, blue: 0.071, alpha: 1) }
        if tema == "claro" { return UIColor(red: 0.949, green: 0.957, blue: 0.973, alpha: 1) }
        return .systemBackground
    }

    // ---------- hablarle a la pagina ----------

    private func aJs(_ codigo: String) {
        DispatchQueue.main.async { [weak self] in
            self?.web.evaluateJavascript(codigo)
        }
    }

    func webView(_ vista: WKWebView, didFinish navegacion: WKNavigation!) {
        paginaLista = true
        Diagnostico.paginaCargo = true
        Vigilancia.compartida.anotar("la pagina termino de cargar")
        puente.refrescarBanderas()
        entregarEnlace()
    }

    func webView(_ vista: WKWebView, didFail navegacion: WKNavigation!, withError error: Error) {
        Vigilancia.compartida.anotar("fallo la carga: \(error.localizedDescription)")
    }

    @objc private func volvio() {
        puente.refrescarBanderas()
        aJs("window.nativoDespierta && window.nativoDespierta()")
    }

    // ---------- el enlace del QR ----------

    func recibirEnlace(_ url: URL) {
        guard url.scheme?.lowercased() == "salasegura" else { return }
        enlacePendiente = url.absoluteString
        Diagnostico.enlaceLlego = true
        Vigilancia.compartida.anotar("llego el enlace \(url.absoluteString)")
        if paginaLista { entregarEnlace() }
    }

    private func entregarEnlace() {
        guard let u = enlacePendiente else { return }
        enlacePendiente = nil
        aJs("window.nativoEnlace && window.nativoEnlace(\(Red.comoTexto(u)))")
    }

    // ---------- diagnostico ----------

    private func ponerBotonDiagnostico() {
        let b = UIButton(type: .system)
        b.setTitle("diag", for: .normal)
        b.titleLabel?.font = .systemFont(ofSize: 11, weight: .semibold)
        b.setTitleColor(.secondaryLabel, for: .normal)
        b.backgroundColor = UIColor.secondarySystemFill.withAlphaComponent(0.5)
        b.layer.cornerRadius = 11
        b.alpha = 0.6
        b.addTarget(self, action: #selector(abrirDiagnostico), for: .touchUpInside)
        b.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(b)
        NSLayoutConstraint.activate([
            b.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6),
            b.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -6),
            b.widthAnchor.constraint(equalToConstant: 44),
            b.heightAnchor.constraint(equalToConstant: 22)
        ])
    }

    @objc func abrirDiagnostico() {
        guard presentedViewController == nil else { return }
        let d = UINavigationController(rootViewController: Diagnostico())
        present(d, animated: true)
    }

    /// Agitar el telefono tambien abre el diagnostico: en la prueba es mas
    /// comodo decir "agitalo" que explicar donde esta el boton.
    override var canBecomeFirstResponder: Bool { true }

    override func motionEnded(_ movimiento: UIEvent.EventSubtype, with evento: UIEvent?) {
        if movimiento == .motionShake { abrirDiagnostico() }
    }

    override func viewDidAppear(_ animado: Bool) {
        super.viewDidAppear(animado)
        becomeFirstResponder()
    }
}

extension WKWebView {
    /// Envoltorio corto para no repetir el completion vacio en cada llamada.
    func evaluateJavascript(_ codigo: String) {
        evaluateJavaScript(codigo) { _, fallo in
            guard let fallo = fallo else { return }
            let e = fallo as NSError
            // 5 = la pagina devolvio undefined; pasa siempre y no es un error.
            if e.code != 5 { Vigilancia.compartida.anotar("JS: \(e.localizedDescription)") }
        }
    }
}
