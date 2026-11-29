using System;
using System.Net;
using System.Threading;
using System.Threading.Tasks;
using Mono.Nat;

namespace WildCards.Agent
{
    // Asks the router (UPnP IGD or NAT-PMP) to forward the gate port to this
    // PC while hosting, and for its public address, which goes in the lobby
    // code. Closed again when hosting stops. (From Hordes of Azeroth's
    // CoopPorts.)
    sealed class LobbyPorts
    {
        static readonly TimeSpan DiscoveryTime = TimeSpan.FromSeconds(6);
        const string Description = "Wild Cards of Azeroth lobby";

        INatDevice m_device;
        Mapping m_mapping;

        public string Problem { get; private set; } = "";
        public IPAddress PublicAddress { get; private set; }

        public async Task<bool> OpenAsync(int port)
        {
            if (Environment.GetEnvironmentVariable("WC_SKIP_UPNP") == "1")
            {
                Problem = "Router port opening is turned off (WC_SKIP_UPNP).";
                return false;
            }
            TaskCompletionSource<INatDevice> found = new TaskCompletionSource<INatDevice>(TaskCreationOptions.RunContinuationsAsynchronously);
            void OnFound(object sender, DeviceEventArgs e) => found.TrySetResult(e.Device);
            NatUtility.DeviceFound += OnFound;
            try
            {
                NatUtility.StartDiscovery();
                Task winner = await Task.WhenAny(found.Task, Task.Delay(DiscoveryTime));
                if (winner != found.Task)
                {
                    Problem = "Your router didn't answer a request to open the port (UPnP may be off).";
                    return false;
                }
                m_device = found.Task.Result;
                m_mapping = new Mapping(Protocol.Tcp, port, port, 0, Description);
                await m_device.CreatePortMapAsync(m_mapping);
                try
                {
                    PublicAddress = await m_device.GetExternalIPAsync();
                }
                catch (Exception)
                {
                    PublicAddress = null;
                }
                return true;
            }
            catch (Exception exception)
            {
                Problem = "Your router refused to open the port: " + exception.Message;
                return false;
            }
            finally
            {
                NatUtility.DeviceFound -= OnFound;
                NatUtility.StopDiscovery();
            }
        }

        public async Task CloseAsync()
        {
            if (m_device == null || m_mapping == null)
                return;
            try
            {
                using CancellationTokenSource timeout = new CancellationTokenSource(TimeSpan.FromSeconds(3));
                await m_device.DeletePortMapAsync(m_mapping).WaitAsync(timeout.Token);
            }
            catch (Exception)
            {
            }
            m_device = null;
            m_mapping = null;
            PublicAddress = null;
        }
    }
}
