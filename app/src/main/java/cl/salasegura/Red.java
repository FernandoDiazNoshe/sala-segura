package cl.salasegura;

import java.io.BufferedReader;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;

/** Peticiones a la base de datos. Firebase responde JSON por https. */
public final class Red {

    public static class Respuesta {
        public final int codigo;
        public final String texto;
        Respuesta(int codigo, String texto) { this.codigo = codigo; this.texto = texto; }
        public boolean bien() { return codigo >= 200 && codigo < 300; }
    }

    private Red() {}

    /** No usar en el hilo principal. */
    public static Respuesta pedir(String metodo, String direccion, String cuerpo) {
        HttpURLConnection c = null;
        try {
            URL u = new URL(direccion);
            if (!"https".equalsIgnoreCase(u.getProtocol())) return new Respuesta(0, "solo https");
            c = (HttpURLConnection) u.openConnection();
            c.setConnectTimeout(8000);
            c.setReadTimeout(8000);
            c.setRequestMethod("PATCH".equals(metodo) ? "POST" : metodo);
            if ("PATCH".equals(metodo)) c.setRequestProperty("X-HTTP-Method-Override", "PATCH");
            if (cuerpo != null && !cuerpo.isEmpty()) {
                c.setDoOutput(true);
                c.setRequestProperty("Content-Type", "application/json; charset=utf-8");
                OutputStream os = c.getOutputStream();
                os.write(cuerpo.getBytes(StandardCharsets.UTF_8));
                os.close();
            }
            int codigo = c.getResponseCode();
            InputStream is = (codigo >= 200 && codigo < 400) ? c.getInputStream() : c.getErrorStream();
            StringBuilder sb = new StringBuilder();
            if (is != null) {
                BufferedReader r = new BufferedReader(new InputStreamReader(is, StandardCharsets.UTF_8));
                String linea;
                while ((linea = r.readLine()) != null) sb.append(linea);
                r.close();
            }
            return new Respuesta(codigo, sb.toString());
        } catch (Throwable e) {
            return new Respuesta(0, String.valueOf(e.getMessage()));
        } finally {
            if (c != null) c.disconnect();
        }
    }

    /** Arma la direccion de un documento: <base>/<ruta>.json */
    public static String ruta(String base, String camino) {
        return base.replaceAll("/+$", "") + "/" + camino + ".json";
    }
}
