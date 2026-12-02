using System;
using System.Threading;
using System.Threading.Tasks;

namespace WildCards.Agent
{
    // WildCardsAgent [--port 3727] [--secret <hex>] [--log <file>]
    //
    // The standalone agent, for development (tools\start-agent.ps1): the
    // launcher runs the same thing inside itself (LobbyService) while you play.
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
                Console.Error.WriteLine("Usage: WildCardsAgent [--port 3727] [--secret <hex>] [--log <file>]");
                return 2;
            }

            using CancellationTokenSource stop = new CancellationTokenSource();
            Console.CancelKeyPress += (_, e) => { e.Cancel = true; stop.Cancel(); };

            LobbyService agent = new LobbyService(options);
            try
            {
                agent.Start();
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

            agent.Stop();
            return 0;
        }
    }
}
