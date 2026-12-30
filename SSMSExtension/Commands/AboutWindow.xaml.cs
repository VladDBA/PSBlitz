using System;
using System.Diagnostics;
using System.Windows.Navigation;
using Microsoft.VisualStudio.PlatformUI;

namespace PSBlitzSsms.Commands;

public partial class AboutWindow : DialogWindow
{
    public AboutWindow(string nameAndVersion, string summary, string hostDetails)
    {
        InitializeComponent();
        NameAndVersion.Text = nameAndVersion;
        Summary.Text = summary;
        HostDetails.Text = hostDetails;
    }

    private void OnRequestNavigate(object sender, RequestNavigateEventArgs e)
    {
        try
        {
            using (Process.Start(new ProcessStartInfo(e.Uri.AbsoluteUri) { UseShellExecute = true }))
            {
            }
        }
        catch (Exception ex)
        {
            Log.Error($"{e.Uri.AbsoluteUri} could not be opened.", ex);
        }

        e.Handled = true;
    }
}
