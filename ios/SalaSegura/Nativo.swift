import AudioToolbox
import Foundation
import UIKit
import WebKit

/// El puente que usa index.html. Tiene que ofrecer exactamente los mismos diez
/// metodos que la clase Puente de MainActivity.java, con los mismos nombres.
///
/// El problema que resuelve: en Android, Java y la pagina comparten hilo, asi
/// que N.leer("nombre") devuelve el texto en la misma linea. En iOS el puente
/// de WKWebView es asincrono y no puede devolver nada.
///
/// La salida: Swift siembra los valores guardados dentro de la pagina antes de
/// que corra el codigo de index.html, y los mantiene al dia desde afuera. Asi
/// leer() y vigilando() siguen devolviendo al tiro, pero leen de una copia
/// local. El index.html no se toca ni una coma.
final class Nativo: NSObject, WKScriptMessageHandler {

    static let canal = "nativo"
    private static let prefijo = "ss."
    private static let claves = ["id", "nombre", "rol", "sala", "tema", "url"]

    private let memoria = UserDefaults.standard
    /// Lo pone VistaWeb para poder hablarle a la pagina.
    var aJs: ((String) -> Void)?

    // ---------- la siembra ----------

    /// El guion que se inyecta antes que index.html, con los valores ya dentro.
    func guion() -> String {
        var guardado: [String: String] = [:]
        for k in Nativo.claves {
            if let v = memoria.string(forKey: Nativo.prefijo + k), !v.isEmpty { guardado[k] = v }
        }
        let semilla = Vigilancia.comoJson(guardado) ?? "{}"
        let banderas = Vigilancia.comoJson([
            "vigilando": Vigilancia.compartida.enMarcha,
            "audifonos": Audio.hayAudifonos(),
            "llamada": Llamadas.compartido.enLlamada
        ]) ?? "{}"

        return """
        (function(){
          var guardado = \(semilla);
          var banderas = \(banderas);
          function manda(fn, args){
            try { window.webkit.messageHandlers.\(Nativo.canal).postMessage({fn:fn, args:args||[]}); }
            catch(e){}
          }
          window.__ssBanderas = function(b){ if (b) { for (var k in b) banderas[k] = b[k]; } };
          window.__ssGuardado = function(k, v){ guardado[k] = v; };
          window.Nativo = {
            leer: function(k){
              var v = guardado[k];
              return (v === undefined || v === null) ? '' : String(v);
            },
            guardar: function(k, v){
              guardado[k] = (v === null || v === undefined) ? '' : String(v).trim();
              manda('guardar', [String(k), guardado[k]]);
            },
            vibrar: function(ms){ manda('vibrar', [ms | 0]); },
            vigilando: function(){ return !!banderas.vigilando; },
            audifonos: function(){ return !!banderas.audifonos; },
            llamada: function(){ return !!banderas.llamada; },
            pantallaViva: function(b){ manda('pantallaViva', [!!b]); },
            iniciarVigilancia: function(base, sala, id, nombre){
              banderas.vigilando = true;
              manda('iniciarVigilancia', [String(base), String(sala), String(id), String(nombre)]);
            },
            detenerVigilancia: function(){
              banderas.vigilando = false;
              manda('detenerVigilancia', []);
            },
            pedir: function(id, metodo, url, cuerpo){
              manda('pedir', [id | 0, String(metodo), String(url), cuerpo ? String(cuerpo) : '']);
            }
          };
        })();
        """
    }

    // ---------- los mensajes que llegan de la pagina ----------

    func userContentController(_ controlador: WKUserContentController,
                               didReceive mensaje: WKScriptMessage) {
        guard mensaje.name == Nativo.canal,
              let cuerpo = mensaje.body as? [String: Any],
              let fn = cuerpo["fn"] as? String else { return }
        let args = (cuerpo["args"] as? [Any]) ?? []

        switch fn {

        case "guardar":
            guard args.count >= 2, let k = args[0] as? String else { return }
            let v = (args[1] as? String) ?? ""
            memoria.set(v, forKey: Nativo.prefijo + k)

        case "vibrar":
            let ms = (args.first as? Int) ?? (args.first as? Double).map { Int($0) } ?? 400
            vibrar(ms)

        case "pantallaViva":
            let viva = (args.first as? Bool) ?? false
            UIApplication.shared.isIdleTimerDisabled = viva
            Vigilancia.compartida.anotar("pantalla siempre encendida: \(viva ? "si" : "no")")

        case "iniciarVigilancia":
            guard args.count >= 4 else { return }
            let t = args.map { ($0 as? String) ?? "" }
            Vigilancia.compartida.iniciar(base: t[0], sala: t[1], id: t[2], nombre: t[3])
            refrescarBanderas()

        case "detenerVigilancia":
            Vigilancia.compartida.parar()
            refrescarBanderas()

        case "pedir":
            guard args.count >= 3 else { return }
            let id = (args[0] as? Int) ?? (args[0] as? Double).map { Int($0) } ?? 0
            let metodo = (args[1] as? String) ?? "GET"
            let url = (args[2] as? String) ?? ""
            let cuerpo = args.count > 3 ? (args[3] as? String) : nil
            pedir(id: id, metodo: metodo, url: url, cuerpo: cuerpo)

        default:
            break
        }
    }

    // ---------- lo que hace cada cosa ----------

    /// iOS no sabe vibrar por una cantidad de milisegundos: da un golpe y
    /// listo. Para los 420 ms que pide la pagina, un golpe alcanza.
    private func vibrar(_ ms: Int) {
        let golpes = max(1, min(3, ms / 400))
        for i in 0..<golpes {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.6) {
                AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
            }
        }
    }

    private func pedir(id: Int, metodo: String, url: String, cuerpo: String?) {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let r = Red.pedir(metodo, url, cuerpo)
            Diagnostico.ultimaRespuestaFirebase = r.codigo
            let js = "window.nativoRespuesta && window.nativoRespuesta("
                + "\(id),\(r.codigo),\(Red.comoTexto(r.texto)))"
            DispatchQueue.main.async { self?.aJs?(js) }
        }
    }

    /// Mantiene al dia la copia que lee la pagina.
    func refrescarBanderas() {
        let b = Vigilancia.comoJson([
            "vigilando": Vigilancia.compartida.enMarcha,
            "audifonos": Audio.hayAudifonos(),
            "llamada": Llamadas.compartido.enLlamada
        ]) ?? "{}"
        aJs?("window.__ssBanderas && window.__ssBanderas(\(b))")
    }
}
