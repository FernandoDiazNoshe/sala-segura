import UIKit

/// Sin SceneDelegate a proposito: el Info.plist no declara escenas, asi que la
/// app usa el ciclo de vida clasico. Menos archivos y menos cosas que puedan
/// fallar la tarde de la prueba.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate {

    var window: UIWindow?
    private(set) var vista: VistaWeb?

    func application(_ app: UIApplication,
                     didFinishLaunchingWithOptions opciones: [UIApplication.LaunchOptionsKey: Any]?)
    -> Bool {
        Diagnostico.arranque = Date()
        Vigilancia.compartida.anotar("la app arranco")

        let v = VistaWeb()
        vista = v

        let w = UIWindow(frame: UIScreen.main.bounds)
        w.rootViewController = v
        w.makeKeyAndVisible()
        window = w

        if let u = opciones?[.url] as? URL { v.recibirEnlace(u) }
        return true
    }

    /// El QR del profesor abre salasegura://s/CODIGO
    func application(_ app: UIApplication, open url: URL,
                     options: [UIApplication.OpenURLOptionsKey: Any] = [:]) -> Bool {
        vista?.recibirEnlace(url)
        return true
    }
}
