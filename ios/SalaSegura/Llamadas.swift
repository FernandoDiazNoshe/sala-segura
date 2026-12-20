import CallKit
import Foundation

/// Avisa si hay una llamada en curso. Equivale a AudioManager.getMode() en
/// Android, pero aqui el sistema nos lo cuenta en vez de preguntarlo.
///
/// Limite conocido: CallKit ve las llamadas normales y las de apps que se
/// registran en CallKit (WhatsApp, Telegram y la mayoria lo hacen). Una app que
/// no lo use no aparece. En China continental CallKit viene recortado.
final class Llamadas: NSObject, CXCallObserverDelegate {

    static let compartido = Llamadas()

    private let observador = CXCallObserver()
    private(set) var enLlamada = false
    var alCambiar: ((Bool) -> Void)?

    private override init() {
        super.init()
        observador.setDelegate(self, queue: .main)
        refrescar()
    }

    /// Hay que llamarlo una vez al arrancar para que el observador quede vivo.
    func despertar() {}

    @discardableResult
    func refrescar() -> Bool {
        enLlamada = observador.calls.contains { !$0.hasEnded }
        return enLlamada
    }

    func callObserver(_ observador: CXCallObserver, callChanged llamada: CXCall) {
        let antes = enLlamada
        refrescar()
        if antes != enLlamada { alCambiar?(enLlamada) }
    }
}
