import AVFoundation

/// Lee la salida de audio del telefono. Es el equivalente de
/// AudioManager.getDevices(GET_DEVICES_OUTPUTS) en Android.
enum Audio {

    /// Salidas que cuentan como "audifonos" para efectos de la prueba.
    private static let sospechosas: Set<AVAudioSession.Port> = [
        .headphones,
        .bluetoothA2DP,
        .bluetoothHFP,
        .bluetoothLE,
        .usbAudio,
        .carAudio,
        .airPlay
    ]

    static func hayAudifonos() -> Bool {
        for salida in AVAudioSession.sharedInstance().currentRoute.outputs
        where sospechosas.contains(salida.portType) {
            return true
        }
        return false
    }

    /// Para la pantalla de diagnostico: que esta viendo el telefono ahora mismo.
    static func descripcion() -> String {
        let salidas = AVAudioSession.sharedInstance().currentRoute.outputs
        if salidas.isEmpty { return "sin salida" }
        return salidas.map { "\($0.portName) · \($0.portType.rawValue)" }.joined(separator: " / ")
    }
}
