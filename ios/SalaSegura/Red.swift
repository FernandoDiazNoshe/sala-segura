import Foundation

/// Peticiones a la base de datos. Firebase responde JSON por https.
/// Espejo de Red.java, con una diferencia a favor: URLSession sí habla PATCH
/// de verdad, asi que aqui no hace falta el truco del X-HTTP-Method-Override.
enum Red {

    struct Respuesta {
        let codigo: Int
        let texto: String
        var bien: Bool { codigo >= 200 && codigo < 300 }
    }

    /// No llamar desde el hilo principal: bloquea hasta tener respuesta.
    static func pedir(_ metodo: String, _ direccion: String, _ cuerpo: String?) -> Respuesta {
        guard let u = URL(string: direccion), (u.scheme ?? "").lowercased() == "https" else {
            return Respuesta(codigo: 0, texto: "solo https")
        }

        var p = URLRequest(url: u)
        p.httpMethod = metodo
        p.timeoutInterval = 8
        if let c = cuerpo, !c.isEmpty {
            p.httpBody = Data(c.utf8)
            p.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        }

        var salida = Respuesta(codigo: 0, texto: "sin respuesta")
        let espera = DispatchSemaphore(value: 0)

        let tarea = URLSession.shared.dataTask(with: p) { datos, resp, error in
            if let e = error {
                salida = Respuesta(codigo: 0, texto: e.localizedDescription)
            } else {
                let codigo = (resp as? HTTPURLResponse)?.statusCode ?? 0
                let texto = datos.flatMap { String(data: $0, encoding: .utf8) } ?? ""
                salida = Respuesta(codigo: codigo, texto: texto)
            }
            espera.signal()
        }
        tarea.resume()

        if espera.wait(timeout: .now() + 12) == .timedOut {
            tarea.cancel()
            return Respuesta(codigo: 0, texto: "tiempo agotado")
        }
        return salida
    }

    /// Arma la direccion de un documento: <base>/<ruta>.json
    static func ruta(_ base: String, _ camino: String) -> String {
        var b = base
        while b.hasSuffix("/") { b.removeLast() }
        return b + "/" + camino + ".json"
    }

    /// Texto listo para pegar dentro de una llamada de JavaScript.
    static func comoTexto(_ s: String?) -> String {
        let datos = try? JSONSerialization.data(withJSONObject: [s ?? ""], options: [])
        guard let d = datos, var t = String(data: d, encoding: .utf8) else { return "\"\"" }
        t.removeFirst()
        t.removeLast()
        return t
    }
}
