// DeepSeek Harness Launcher
// 1) Encerra o servidor "dsh web" anterior (codigo/bundles velhos em memoria).
// 2) Inicia um servidor novo do checkout atual (sem abrir navegador sozinho).
// 3) Captura a URL autenticada (com token) do stdout.
// 4) Abre o Edge/Chrome em tela cheia nessa URL.
// 5) Mantem o servidor vivo enquanto o launcher estiver aberto.
// Use --keep para NAO reiniciar (reaproveita o servidor que ja estiver na porta).
// Compilar com: C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe /nologo /target:exe /reference:System.Management.dll /out:DshHarnessLauncher.exe DshHarnessLauncher.cs
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Management;
using System.Net.Sockets;
using System.Text.RegularExpressions;
using System.Threading;

class DshHarnessLauncher
{
    const string Checkout = @"C:\workspace\Franklin's Project\deepseek-harness";
    const string NodeExe  = @"C:\nvm4w\nodejs\node.exe";
    const int    Port     = 3080;

    static readonly Regex UrlRegex = new Regex(@"dsh web:\s*(http\S+)", RegexOptions.Compiled);

    // Caminhos dos navegadores que suportam --start-fullscreen. Chrome primeiro
    // (preferência do usuário); Edge como fallback.
    static readonly string[] Browsers = new string[]
    {
        @"C:\Program Files\Google\Chrome\Application\chrome.exe",
        @"C:\Program Files (x86)\Google\Chrome\Application\chrome.exe",
        @"C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe",
        @"C:\Program Files\Microsoft\Edge\Application\msedge.exe",
    };

    static int Main(string[] args)
    {
        bool keepExisting = Array.IndexOf(args, "--keep") >= 0;

        Console.WriteLine("DeepSeek Harness Launcher");
        Console.WriteLine("=========================");
        Console.WriteLine("Checkout: " + Checkout);

        // 0) Um servidor antigo segurando a porta continua servindo o roster de
        // plugins que ele carregou na memoria quando subiu, enquanto o HMR dele
        // ja troca os bundles em disco pelo codigo de agora. O roster velho nao
        // tem os pacotes novos, entao servicos como fileUpload/sessions nunca
        // aparecem e as plugins ficam "pending" para sempre: a pagina mostra
        // "Failed to load plugins". Reiniciar e o unico jeito de ficar com o
        // codigo atual, entao o padrao e sempre subir um servidor novo.
        if (!keepExisting)
        {
            StopPreviousHarness();
            if (!WaitForPortFree(8000))
            {
                Console.WriteLine();
                Console.WriteLine("A porta " + Port + " continua ocupada por outro processo (que nao e o harness).");
                Console.WriteLine("Descubra com: netstat -ano | findstr :" + Port);
                Console.WriteLine("Feche esse processo e rode o launcher de novo.");
                WaitForExitKey();
                return 1;
            }
        }

        // 1) Inicia o servidor, capturando stdout/stderr.
        ProcessStartInfo psi = new ProcessStartInfo();
        psi.FileName = NodeExe;
        psi.Arguments = "--import tsx/esm apps/cli/src/bin.ts web --no-open --port " + Port;
        psi.WorkingDirectory = Checkout;
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;
        psi.RedirectStandardOutput = true;
        psi.RedirectStandardError = true;

        Process server;
        try
        {
            server = Process.Start(psi);
        }
        catch (Exception ex)
        {
            Console.WriteLine("Falha ao iniciar o harness: " + ex.Message);
            WaitForExitKey();
            return 1;
        }

        Console.WriteLine("Servidor iniciado (PID " + server.Id + "). Aguardando a URL com token...");
        Console.WriteLine();

        string foundUrl = null;

        // Leitura em background do stdout e stderr.
        Thread stdoutThread = new Thread(delegate ()
        {
            try
            {
                string line;
                while ((line = server.StandardOutput.ReadLine()) != null)
                {
                    Console.WriteLine(line);
                    Match m = UrlRegex.Match(line);
                    if (m.Success && foundUrl == null)
                    {
                        foundUrl = m.Groups[1].Value;
                    }
                }
            }
            catch { }
        });
        stdoutThread.IsBackground = true;
        stdoutThread.Start();

        Thread stderrThread = new Thread(delegate ()
        {
            try
            {
                string line;
                while ((line = server.StandardError.ReadLine()) != null)
                {
                    Console.WriteLine("[stderr] " + line);
                }
            }
            catch { }
        });
        stderrThread.IsBackground = true;
        stderrThread.Start();

        // 2) Aguarda a URL com token (timeout generoso para o primeiro boot).
        int attempts = 0;
        while (foundUrl == null && attempts < 120)
        {
            if (server.HasExited)
            {
                Console.WriteLine("O servidor encerrou antes de imprimir a URL (veja a saida acima).");
                WaitForExitKey();
                return 1;
            }
            Thread.Sleep(500);
            attempts++;
        }

        // 3) Abre o navegador em tela cheia.
        if (foundUrl != null)
        {
            Console.WriteLine();
            Console.WriteLine("URL encontrada: " + foundUrl);
            Console.WriteLine("Abrindo em tela cheia...");
            OpenFullScreen(foundUrl);
        }
        else
        {
            Console.WriteLine("Nao foi possivel detectar a URL com token a tempo.");
            Console.WriteLine("Abra manualmente a linha 'dsh web: http://...?token=...' impressa acima.");
        }

        // 4) Mantem o launcher vivo enquanto o servidor roda.
        Console.WriteLine();
        Console.WriteLine("Servidor em execucao. Encerre esta janela para parar o harness.");
        server.WaitForExit();
        Console.WriteLine("Servidor encerrado.");
        WaitForExitKey();
        return 0;
    }

    /// <summary>
    /// Encerra qualquer instancia anterior de "dsh web" deste checkout. E o que
    /// garante que a pagina servida use os bundles e o roster de plugins atuais.
    /// </summary>
    static void StopPreviousHarness()
    {
        List<Process> stale = new List<Process>();
        try
        {
            using (ManagementObjectSearcher searcher = new ManagementObjectSearcher(
                "SELECT ProcessId, CommandLine FROM Win32_Process WHERE Name = 'node.exe'"))
            {
                foreach (ManagementBaseObject row in searcher.Get())
                {
                    string commandLine = row["CommandLine"] as string;
                    if (commandLine == null) continue;
                    if (commandLine.IndexOf("bin.ts", StringComparison.OrdinalIgnoreCase) < 0) continue;
                    if (commandLine.IndexOf(" web", StringComparison.OrdinalIgnoreCase) < 0) continue;
                    if (commandLine.IndexOf("--port", StringComparison.OrdinalIgnoreCase) < 0) continue;
                    int pid = Convert.ToInt32(row["ProcessId"]);
                    if (pid == Process.GetCurrentProcess().Id) continue;
                    try { stale.Add(Process.GetProcessById(pid)); } catch { }
                }
            }
        }
        catch (Exception ex)
        {
            Console.WriteLine("[aviso] nao consegui listar os processos node: " + ex.Message);
        }

        foreach (Process p in stale)
        {
            try
            {
                Console.WriteLine("Encerrando o harness anterior (PID " + p.Id + ") para subir o codigo atual...");
                p.Kill();
                p.WaitForExit(5000);
            }
            catch (Exception ex)
            {
                Console.WriteLine("[aviso] falha ao encerrar o PID " + p.Id + ": " + ex.Message);
            }
        }
    }

    static bool WaitForPortFree(int timeoutMs)
    {
        int waited = 0;
        while (waited < timeoutMs && IsPortOpen(Port))
        {
            Thread.Sleep(200);
            waited += 200;
        }
        return !IsPortOpen(Port);
    }

    static bool IsPortOpen(int port)
    {
        try
        {
            using (TcpClient client = new TcpClient())
            {
                IAsyncResult ar = client.BeginConnect("127.0.0.1", port, null, null);
                bool ok = ar.AsyncWaitHandle.WaitOne(700);
                if (ok)
                {
                    client.EndConnect(ar);
                    return true;
                }
            }
        }
        catch { }
        return false;
    }

    static void OpenFullScreen(string url)
    {
        string browser = FindBrowser();
        if (browser != null)
        {
            StartBrowser(browser, url);
        }
        else
        {
            Console.WriteLine("Navegador com suporte a tela cheia nao encontrado; abrindo no padrao.");
            Process.Start(new ProcessStartInfo("cmd.exe", "/c start \"\" \"" + url + "\"")
            {
                UseShellExecute = false,
                CreateNoWindow = true,
            });
        }
    }

    static string FindBrowser()
    {
        foreach (string b in Browsers)
        {
            if (File.Exists(b)) return b;
        }
        return null;
    }

    static void StartBrowser(string browserPath, string url)
    {
        ProcessStartInfo psi = new ProcessStartInfo();
        psi.FileName = browserPath;
        psi.Arguments = "--new-window --start-fullscreen \"" + url + "\"";
        psi.UseShellExecute = true;
        try
        {
            Process.Start(psi);
        }
        catch (Exception ex)
        {
            Console.WriteLine("Falha ao abrir o navegador: " + ex.Message);
        }
    }

    static void WaitForExitKey()
    {
        Console.WriteLine();
        Console.WriteLine("Pressione Enter para fechar...");
        try { Console.ReadLine(); } catch { }
    }
}
