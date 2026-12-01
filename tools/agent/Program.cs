using System;
using System.IO;
using System.Threading;
using System.Threading.Tasks;

namespace WildCards.Agent
{
    // WildCardsAgent --root <game folder> [--port 3727] [--gate 3725] [--db-port 3307] [--secret <hex>]
    //
    // The standalone agent, for development (tools\start-agent.ps1). The
    // launcher runs the same lobby inside itself (LobbyService).
    //
    // The secret (or WC_AGENT_SECRET) is what the client must send with every
    // call; whoever starts the agent makes a new one and passes it to both.
    static class Program
    {
        static async Task<int> Main(string[] args)
        {
            AgentOptions options = AgentOptions.Parse(args);
            if (options == null)
            {
                Console.Error.WriteLine("Usage: WildCardsAgent --root <game folder> [--port 3727] [--gate 3725] [--db-port 3307] [--secret <hex>] [--lobby-dir <folder>] [--server <web address>] [--web-port 8725]");
                return 2;
            }

            using CancellationTokenSource stop = new CancellationTokenSource();
            Console.CancelKeyPress += (_, e) => { e.Cancel = true; stop.Cancel(); };

            LobbyService lobby = new LobbyService(options);
            try
            {
                lobby.Start();
                if (!string.IsNullOrEmpty(options.ServerAddress))
                {
                    await lobby.StartServerAsync(options.ServerAddress);
                    Console.WriteLine($"Server mode: https://{options.ServerAddress} (website on 127.0.0.1:{options.WebPort})");
                    Console.WriteLine("Admin page: " + lobby.Server.NewAdminLink());
                }
            }
            catch (Exception error)
            {
                Log.Write($"Couldn't start the agent: {error.Message}");
                Console.Error.WriteLine($"Couldn't start the agent: {error.Message}");
                return 1;
            }
            Console.WriteLine($"Wild Cards agent ready on 127.0.0.1:{options.ApiPort}");

            try
            {
                await Task.Delay(Timeout.Infinite, stop.Token);
            }
            catch (OperationCanceledException)
            {
            }

            await lobby.StopAsync();
            return 0;
        }
    }
}
