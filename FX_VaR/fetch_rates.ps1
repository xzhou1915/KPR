# Downloads daily USD rates (units of currency per 1 USD) for weekdays in a date range.
# Source: fawazahmed0 currency-api (free mid rates). No API key, no personal data sent.
param(
    [string]$Start = '2024-03-06',
    [string]$End = (Get-Date -Format 'yyyy-MM-dd'),
    [string]$Currencies = 'thb,try,egp,huf,ils,kes,nok,ngn,cop,mxn,eur',
    [string]$Out = "$PSScriptRoot\fxdata\usd_rates_em.csv"
)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
[Net.ServicePointManager]::DefaultConnectionLimit = 16

Add-Type -ReferencedAssemblies 'System.Net.Http' -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Collections.Concurrent;
using System.Globalization;
using System.Net.Http;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
public static class RateFetcher {
    public static ConcurrentDictionary<string,string> Errors = new ConcurrentDictionary<string,string>();
    public static Dictionary<string,double[]> Run(string[] dates, string[] ccys, int workers) {
        var res = new ConcurrentDictionary<string,double[]>();
        var http = new HttpClient(); http.Timeout = TimeSpan.FromSeconds(30);
        Parallel.ForEach(dates, new ParallelOptions{ MaxDegreeOfParallelism = workers }, d => {
            string[] urls = {
                "https://cdn.jsdelivr.net/npm/@fawazahmed0/currency-api@" + d + "/v1/currencies/usd.min.json",
                "https://" + d + ".currency-api.pages.dev/v1/currencies/usd.min.json" };
            string last = "";
            for (int a = 0; a < 4; a++) {
                try {
                    string s = http.GetStringAsync(urls[a % 2]).Result;
                    var m0 = Regex.Match(s, "\"date\"\\s*:\\s*\"([0-9-]+)\"");
                    if (!m0.Success || m0.Groups[1].Value != d) { last = "date mismatch " + m0.Groups[1].Value; continue; }
                    var v = new double[ccys.Length];
                    for (int i = 0; i < ccys.Length; i++) {
                        var m = Regex.Match(s, "\"" + ccys[i] + "\"\\s*:\\s*([0-9.eE+-]+)");
                        v[i] = m.Success ? double.Parse(m.Groups[1].Value, CultureInfo.InvariantCulture) : double.NaN;
                    }
                    res[d] = v; return;
                } catch (Exception e) { last = e.GetBaseException().Message; Thread.Sleep(300 * (a + 1)); }
            }
            Errors[d] = last;
        });
        return new Dictionary<string,double[]>(res);
    }
}
'@

$ccys = $Currencies.Split(',')
$dates = @()
$d = [datetime]$Start
while ($d -le [datetime]$End) {
    if ($d.DayOfWeek -ne 'Saturday' -and $d.DayOfWeek -ne 'Sunday') { $dates += $d.ToString('yyyy-MM-dd') }
    $d = $d.AddDays(1)
}
$r = [RateFetcher]::Run($dates, $ccys, 12)
$inv = [Globalization.CultureInfo]::InvariantCulture
$lines = @('date,' + ($ccys -join ','))
foreach ($k in ($r.Keys | Sort-Object)) { $lines += $k + ',' + (($r[$k] | ForEach-Object { $_.ToString('R', $inv) }) -join ',') }
New-Item -ItemType Directory -Force (Split-Path $Out) | Out-Null
[IO.File]::WriteAllLines($Out, $lines)
"requested $($dates.Count), got $($r.Count), missing $([RateFetcher]::Errors.Count)"
[RateFetcher]::Errors.GetEnumerator() | Sort-Object Key | ForEach-Object { "$($_.Key): $($_.Value)" } | Select-Object -First 40
$lines[1]; $lines[-3..-1]
