// Roteador Seguro: janela do programa.
// Compila com o compilador que ja vem no Windows (C# 5, .NET Framework 4.x). Veja Compilar.ps1.
//
// O que este arquivo faz:
//   1. abre um servidor que so aceita conexoes deste computador (127.0.0.1), em porta aleatoria;
//   2. mostra a interface em uma janela do Edge, sem instalar nada;
//   3. roda o mesmo RoteadorSeguro.ps1 do projeto e repassa o andamento para a janela.
// Nada e gravado em disco e nenhum dado sai deste computador por aqui.

using System;
using System.Collections;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Management.Automation;
using System.Management.Automation.Runspaces;
using System.Net;
using System.Net.Sockets;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("Roteador Seguro")]
[assembly: AssemblyProduct("Roteador Seguro")]
[assembly: AssemblyDescription("Verifica a seguranca do roteador e do modem da sua casa")]
[assembly: AssemblyCopyright("Licenca MIT")]
[assembly: AssemblyVersion("0.4.0.0")]
[assembly: AssemblyFileVersion("0.4.0.0")]

// Fila de eventos do teste para a janela.
public sealed class Ponte
{
    private readonly List<string> eventos = new List<string>();

    public void Evento(string json)
    {
        lock (eventos) { eventos.Add(json); Monitor.PulseAll(eventos); }
    }

    // Espera ate haver novidade, para a janela nao precisar perguntar toda hora.
    public string Desde(int n, int esperaMs)
    {
        lock (eventos)
        {
            if (n < 0 || n > eventos.Count) n = eventos.Count;
            if (n == eventos.Count) Monitor.Wait(eventos, esperaMs);
            StringBuilder s = new StringBuilder("{\"n\":").Append(eventos.Count).Append(",\"e\":[");
            for (int i = n; i < eventos.Count; i++) { if (i > n) s.Append(','); s.Append(eventos[i]); }
            return s.Append("]}").ToString();
        }
    }
}

public static class Programa
{
    private static readonly Ponte ponte = new Ponte();
    private static readonly BlockingCollection<string[]> tarefas = new BlockingCollection<string[]>();
    private static string chave, nonce, hospedeiro;
    private static bool demo;
    private static int testando, abertas;
    private static long ultimo, fechar;

    [STAThread]
    public static int Main(string[] args)
    {
        string arquivoEndereco = null;
        for (int i = 0; i < args.Length; i++)
        {
            if (args[i] == "--demo") demo = true;
            // Usado pelos testes: grava o endereco em um arquivo em vez de abrir a janela.
            else if (args[i] == "--endereco" && i + 1 < args.Length) arquivoEndereco = args[++i];
        }
        try
        {
            chave = Aleatorio(); nonce = Aleatorio();
            TcpListener escuta = new TcpListener(IPAddress.Loopback, 0);
            escuta.Start();
            hospedeiro = "127.0.0.1:" + ((IPEndPoint)escuta.LocalEndpoint).Port;
            string url = "http://" + hospedeiro + "/?k=" + chave;

            Thread motor = new Thread(Motor); motor.IsBackground = true; motor.Start();
            Thread porta = new Thread(delegate() { Aceitar(escuta); }); porta.IsBackground = true; porta.Start();

            Interlocked.Exchange(ref ultimo, Agora());
            if (arquivoEndereco != null) File.WriteAllText(arquivoEndereco, url);
            else AbrirJanela(url);
            Vigiar();
            return 0;
        }
        catch (Exception e)
        {
            MessageBox.Show("Não consegui abrir o Roteador Seguro.\n\n" + e.Message, "Roteador Seguro", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return 1;
        }
    }

    private static long Agora() { return Stopwatch.GetTimestamp() / (Stopwatch.Frequency / 1000); }

    private static string Aleatorio()
    {
        byte[] b = new byte[24];
        using (RNGCryptoServiceProvider g = new RNGCryptoServiceProvider()) g.GetBytes(b);
        return BitConverter.ToString(b).Replace("-", "").ToLowerInvariant();
    }

    // Encerra sozinho quando a janela fecha.
    private static void Vigiar()
    {
        bool conectou = false;
        while (true)
        {
            Thread.Sleep(500);
            long agora = Agora(), f = Interlocked.Read(ref fechar), u = Interlocked.Read(ref ultimo);
            if (chegou) conectou = true;
            if (f != 0 && u <= f && agora - f > 3000) return;
            if (Thread.VolatileRead(ref abertas) == 0 && agora - u > (conectou ? 60000 : 180000)) return;
        }
    }
    private static volatile bool chegou, motorParado;

    // ------------------------------------------------------------ janela

    private static void AbrirJanela(string url)
    {
        foreach (string exe in new string[] { "msedge.exe", "chrome.exe" })
        {
            string p = Navegador(exe);
            if (p == null) continue;
            try
            {
                ProcessStartInfo i = new ProcessStartInfo(p, "--app=\"" + url + "\" --window-size=1200,880");
                i.UseShellExecute = false;
                Process.Start(i);
                return;
            }
            catch (Exception) { }
        }
        Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
    }

    private static string Navegador(string exe)
    {
        foreach (RegistryHive raiz in new RegistryHive[] { RegistryHive.LocalMachine, RegistryHive.CurrentUser })
        {
            foreach (RegistryView v in new RegistryView[] { RegistryView.Registry64, RegistryView.Registry32 })
            {
                try
                {
                    using (RegistryKey b = RegistryKey.OpenBaseKey(raiz, v))
                    using (RegistryKey k = b.OpenSubKey(@"SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\" + exe))
                    {
                        string p = k == null ? null : k.GetValue(null) as string;
                        if (p != null) p = p.Trim('"');
                        if (!string.IsNullOrEmpty(p) && File.Exists(p)) return p;
                    }
                }
                catch (Exception) { }
            }
        }
        return null;
    }

    // ------------------------------------------------------------ motor

    private static string Recurso(string nome)
    {
        using (Stream s = Assembly.GetExecutingAssembly().GetManifestResourceStream(nome))
        using (StreamReader r = new StreamReader(s, Encoding.UTF8)) return r.ReadToEnd();
    }

    private static void Motor()
    {
        try
        {
            InitialSessionState estado = InitialSessionState.CreateDefault();
            estado.ExecutionPolicy = Microsoft.PowerShell.ExecutionPolicy.Bypass; // so dentro deste processo
            using (Runspace r = RunspaceFactory.CreateRunspace(estado))
            {
                r.ThreadOptions = PSThreadOptions.UseCurrentThread;
                r.Open();
                Hashtable dados = new Hashtable(StringComparer.OrdinalIgnoreCase);
                foreach (string n in new string[] { "aparelhos", "fabricantes", "operadoras", "alertas" }) dados[n] = Recurso(n + ".csv");
                r.SessionStateProxy.SetVariable("DadosEmbutidos", dados);
                r.SessionStateProxy.SetVariable("Ponte", ponte);
                Script(r, Recurso("RoteadorSeguro.ps1"));
                if (demo) Script(r, Recurso("demonstracao.ps1"));
                Script(r, "$script:AoAvisar = { param($e) $global:Ponte.Evento((ConvertTo-Json -InputObject $e -Depth 6 -Compress)) }; Carregar-Base");
                foreach (string[] t in tarefas.GetConsumingEnumerable())
                {
                    try
                    {
                        using (PowerShell p = PowerShell.Create())
                        {
                            p.Runspace = r; p.AddCommand(t[0]);
                            for (int i = 1; i < t.Length; i++) p.AddArgument(t[i]);
                            p.Invoke();
                        }
                    }
                    catch (Exception) { Erro("O teste parou no meio. Tente de novo."); }
                    finally { if (t[0] == "Testar-Casa") Interlocked.Exchange(ref testando, 0); }
                }
            }
        }
        catch (Exception)
        {
            motorParado = true; // sem motor, um novo teste ficaria esperando para sempre
            Erro("O Windows deste computador não deixou o teste começar. Isso é comum em computadores de empresa.");
        }
    }

    private static void Script(Runspace r, string texto)
    {
        using (PowerShell p = PowerShell.Create()) { p.Runspace = r; p.AddScript(texto, false); p.Invoke(); }
    }

    private static void Erro(string texto) { ponte.Evento("{\"t\":\"erro\",\"texto\":\"" + texto + "\"}"); }

    // ------------------------------------------------------------ servidor local

    private static void Aceitar(TcpListener escuta)
    {
        while (true)
        {
            TcpClient c;
            try { c = escuta.AcceptTcpClient(); } catch (Exception) { Thread.Sleep(50); continue; }
            Thread t = new Thread(delegate()
            {
                try { using (c) Atender(c); } catch (Exception) { }
            });
            t.IsBackground = true; t.Start();
        }
    }

    private static void Atender(TcpClient c)
    {
        c.ReceiveTimeout = 10000; c.SendTimeout = 10000;
        NetworkStream s = c.GetStream();
        string[] linhas = LerCabecalho(s);
        if (linhas == null) return;
        string[] pedido = linhas[0].Split(' ');
        if (pedido.Length < 2) return;
        string host = "", cab = "";
        for (int i = 1; i < linhas.Length; i++)
        {
            int d = linhas[i].IndexOf(':'); if (d < 1) continue;
            string n = linhas[i].Substring(0, d).Trim().ToLowerInvariant(), v = linhas[i].Substring(d + 1).Trim();
            if (n == "host") host = v; else if (n == "x-chave") cab = v;
        }
        int q = pedido[1].IndexOf('?');
        string caminho = q < 0 ? pedido[1] : pedido[1].Substring(0, q);
        Dictionary<string, string> par = Parametros(q < 0 ? "" : pedido[1].Substring(q + 1));

        // O Host confere para barrar sites que apontem um nome para 127.0.0.1.
        if (host != hospedeiro) { Responder(s, "403 Forbidden", "text/plain", "Acesso negado."); return; }

        if (pedido[0] == "GET" && caminho == "/")
        {
            if (!Igual(Pegar(par, "k"), chave)) { Responder(s, "403 Forbidden", "text/plain", "Acesso negado."); return; }
            Tocar();
            Responder(s, "200 OK", "text/html", Recurso("index.html").Replace("{{NONCE}}", nonce).Replace("{{DEMO}}", demo ? "sim" : "nao"));
            return;
        }
        // Outros sites abertos no navegador nao conseguem enviar este cabecalho.
        if (!Igual(cab, chave)) { Responder(s, "403 Forbidden", "text/plain", "Acesso negado."); return; }

        if (pedido[0] == "GET" && caminho == "/api/eventos")
        {
            int n; int.TryParse(Pegar(par, "desde"), out n);
            Tocar(); Interlocked.Increment(ref abertas);
            try { Responder(s, "200 OK", "application/json", ponte.Desde(n, 15000)); }
            finally { Interlocked.Decrement(ref abertas); }
            return;
        }
        if (pedido[0] == "POST" && caminho == "/api/testar")
        {
            Tocar();
            if (motorParado) { Responder(s, "503 Service Unavailable", "text/plain", "O teste não pode começar neste computador."); return; }
            if (Interlocked.CompareExchange(ref testando, 1, 0) == 0) tarefas.Add(new string[] { "Testar-Casa" });
            Responder(s, "200 OK", "application/json", "{}"); return;
        }
        if (pedido[0] == "POST" && caminho == "/api/etiqueta")
        {
            Tocar();
            string texto = Pegar(par, "texto"); if (texto.Length > 60) texto = texto.Substring(0, 60);
            if (Thread.VolatileRead(ref testando) == 0) tarefas.Add(new string[] { "Aplicar-Etiqueta", Pegar(par, "alvo"), texto });
            Responder(s, "200 OK", "application/json", "{}"); return;
        }
        if (pedido[0] == "POST" && caminho == "/api/fechar")
        {
            Interlocked.Exchange(ref fechar, Agora());
            Responder(s, "200 OK", "application/json", "{}"); return;
        }
        Responder(s, "404 Not Found", "text/plain", "Não existe.");
    }

    private static void Tocar() { chegou = true; Interlocked.Exchange(ref ultimo, Agora()); }

    private static string[] LerCabecalho(Stream s)
    {
        byte[] b = new byte[16384]; int n = 0;
        while (n < b.Length)
        {
            int l = s.Read(b, n, b.Length - n); if (l <= 0) return null;
            n += l;
            string t = Encoding.ASCII.GetString(b, 0, n); int f = t.IndexOf("\r\n\r\n", StringComparison.Ordinal);
            if (f >= 0) return t.Substring(0, f).Split(new string[] { "\r\n" }, StringSplitOptions.None);
        }
        return null;
    }

    private static Dictionary<string, string> Parametros(string q)
    {
        Dictionary<string, string> d = new Dictionary<string, string>();
        foreach (string p in q.Split('&'))
        {
            int i = p.IndexOf('='); if (i < 1) continue;
            d[p.Substring(0, i)] = Uri.UnescapeDataString(p.Substring(i + 1).Replace('+', ' '));
        }
        return d;
    }

    private static string Pegar(Dictionary<string, string> d, string n) { string v; return d.TryGetValue(n, out v) ? v : ""; }

    private static bool Igual(string a, string b)
    {
        if (a.Length != b.Length) return false;
        int x = 0; for (int i = 0; i < a.Length; i++) x |= a[i] ^ b[i];
        return x == 0;
    }

    private static void Responder(Stream s, string estado, string tipo, string corpo)
    {
        byte[] c = Encoding.UTF8.GetBytes(corpo);
        byte[] h = Encoding.ASCII.GetBytes("HTTP/1.1 " + estado + "\r\nContent-Type: " + tipo + "; charset=utf-8\r\nContent-Length: " + c.Length +
            "\r\nConnection: close\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nReferrer-Policy: no-referrer\r\n" +
            "Content-Security-Policy: default-src 'none'; style-src 'unsafe-inline'; script-src 'nonce-" + nonce + "'; connect-src 'self'; img-src data:; base-uri 'none'; form-action 'none'; frame-ancestors 'none'\r\n\r\n");
        s.Write(h, 0, h.Length); s.Write(c, 0, c.Length); s.Flush();
    }
}
