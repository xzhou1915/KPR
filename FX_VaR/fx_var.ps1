# N-day FX VaR and expected shortfall from a CSV of daily USD rates.
# -Positions 'ccy=amount,...' : USD millions, + = long the currency / short USD.
# -Alias 'xxx=yyy'            : price currency xxx off yyy's rate (constant ratio => identical returns).
param(
    [Parameter(Mandatory = $true)][string]$Positions,
    [string]$Alias = '',
    [string]$Rates = '',
    [string]$Start = '', [string]$End = '',
    [int]$Horizon = 5, [double]$Confidence = 0.95, [double]$Lambda = 0.94,
    [switch]$Check
)
$ErrorActionPreference = 'Stop'
if (-not $Rates) { $Rates = Join-Path $PSScriptRoot 'fxdata\usd_rates_em.csv' }
$inv = [Globalization.CultureInfo]::InvariantCulture
$aliasMap = @{}; foreach ($a in $Alias.Split(',')) { if ($a) { $k, $v = $a.Split('='); $aliasMap[$k.Trim().ToLower()] = $v.Trim().ToLower() } }
$pos = @(); foreach ($p in $Positions.Split(',')) { $k, $v = $p.Split('='); $pos += [pscustomobject]@{ Ccy = $k.Trim().ToLower(); Amt = [double]::Parse($v, $inv) } }

$rows = @(Import-Csv $Rates)
if ($Start) { $rows = @($rows | Where-Object { $_.date -ge $Start }) }
if ($End) { $rows = @($rows | Where-Object { $_.date -le $End }) }
$n = $rows.Count; $m = $pos.Count
$S = New-Object 'double[,]' $n, $m
for ($j = 0; $j -lt $m; $j++) {
    $c = $pos[$j].Ccy; if ($aliasMap.ContainsKey($c)) { $c = $aliasMap[$c] }
    for ($i = 0; $i -lt $n; $i++) { $S[$i, $j] = [double]::Parse($rows[$i].$c, $inv) }
}

if ($Check) {
    foreach ($j in 0..($m - 1)) {
        $mv = for ($i = 1; $i -lt $n; $i++) { [pscustomobject]@{ d = $rows[$i].date; r = 100 * ($S[($i - 1), $j] / $S[$i, $j] - 1) } }
        $zero = @($mv | Where-Object { $_.r -eq 0 }).Count
        $top = $mv | Sort-Object { [math]::Abs($_.r) } -Descending | Select-Object -First 6 | Sort-Object d
        "{0}: unchanged days {1}; largest 1D moves %: {2}" -f $pos[$j].Ccy.ToUpper(), $zero, (($top | ForEach-Object { "$($_.d) $($_.r.ToString('F2'))" }) -join ' | ')
    }
    return
}

function Get-Quantile($sorted, $p) { $h = ($sorted.Count - 1) * $p; $lo = [math]::Floor($h); $hi = [math]::Min($lo + 1, $sorted.Count - 1); $sorted[$lo] + ($h - $lo) * ($sorted[$hi] - $sorted[$lo]) }
function Get-Hist($pl) {
    $s = @($pl | Sort-Object); $q = Get-Quantile $s (1 - $Confidence); $tail = @($s | Where-Object { $_ -le $q })
    [pscustomobject]@{ VaR = -$q; ES = -($tail | Measure-Object -Average).Average; Worst = -$s[0]; Best = $s[-1]; N = $s.Count }
}
$z = 1.6448536; $phi = [math]::Exp(-$z * $z / 2) / [math]::Sqrt(2 * [math]::PI) / (1 - $Confidence)

# historical, overlapping horizon returns
$k = $n - $Horizon
$pl = New-Object 'double[]' $k; $leg = @(); foreach ($j in 0..($m - 1)) { $leg += , (New-Object 'double[]' $k) }
for ($i = 0; $i -lt $k; $i++) { for ($j = 0; $j -lt $m; $j++) { $x = $pos[$j].Amt * ($S[$i, $j] / $S[($i + $Horizon), $j] - 1); $leg[$j][$i] = $x; $pl[$i] += $x } }
$h = Get-Hist $pl
$f = Get-Hist ($pl | ForEach-Object { - $_ })

# daily covariance (zero mean), equal weight and EWMA, scaled by sqrt(horizon)
$t = $n - 1
$R = New-Object 'double[,]' $t, $m
for ($i = 0; $i -lt $t; $i++) { for ($j = 0; $j -lt $m; $j++) { $R[$i, $j] = [math]::Log(($S[$i, $j] / $S[($i + 1), $j])) } }
function Get-Cov($w) {
    $C = New-Object 'double[,]' $m, $m
    for ($a = 0; $a -lt $m; $a++) { for ($b = $a; $b -lt $m; $b++) { $q = 0.0; for ($i = 0; $i -lt $t; $i++) { $q += $w[$i] * $R[$i, $a] * $R[$i, $b] }; $C[$a, $b] = $q; $C[$b, $a] = $q } }
    , $C
}
$wEq = New-Object 'double[]' $t; $wEw = New-Object 'double[]' $t; $sum = 0.0
for ($i = 0; $i -lt $t; $i++) { $wEq[$i] = 1.0 / $t; $wEw[$i] = [math]::Pow($Lambda, $t - 1 - $i); $sum += $wEw[$i] }
for ($i = 0; $i -lt $t; $i++) { $wEw[$i] /= $sum }
function Get-Param($C) {
    $var = 0.0; $marg = New-Object 'double[]' $m
    for ($a = 0; $a -lt $m; $a++) { for ($b = 0; $b -lt $m; $b++) { $marg[$a] += $C[$a, $b] * $pos[$b].Amt }; $var += $pos[$a].Amt * $marg[$a] }
    $sd = [math]::Sqrt($var); $sc = [math]::Sqrt($Horizon) * $z
    [pscustomobject]@{ VaR = $sd * $sc; ES = $sd * [math]::Sqrt($Horizon) * $phi; Comp = @(0..($m - 1) | ForEach-Object { $pos[$_].Amt * $marg[$_] / $sd * $sc }) }
}
$Ceq = Get-Cov $wEq; $Cew = Get-Cov $wEw
$pe = Get-Param $Ceq; $pw = Get-Param $Cew

"Window $($rows[0].date) to $($rows[-1].date): $n rates, $k overlapping $Horizon-day returns. USD millions."
"Historical   VaR {0:F3}  ES {1:F3}  worst {2:F3}  best {3:F3}" -f $h.VaR, $h.ES, $h.Worst, $h.Best
"  if all signs flipped: VaR {0:F3}  ES {1:F3}" -f $f.VaR, $f.ES
"Parametric   VaR {0:F3}  ES {1:F3}" -f $pe.VaR, $pe.ES
"EWMA {0}    VaR {1:F3}  ES {2:F3}" -f $Lambda, $pw.VaR, $pw.ES
$tbl = foreach ($j in 0..($m - 1)) {
    $lh = Get-Hist $leg[$j]
    [pscustomobject]@{ Ccy = $pos[$j].Ccy.ToUpper(); Amt = $pos[$j].Amt; VolPct = [math]::Round(100 * [math]::Sqrt(($Ceq[$j, $j] * 260)), 1); HistVaR = [math]::Round($lh.VaR, 3); ParamVaR = [math]::Round([math]::Abs($pos[$j].Amt) * [math]::Sqrt(($Ceq[$j, $j] * $Horizon)) * $z, 3); CompParam = [math]::Round($pe.Comp[$j], 3); PctParam = [math]::Round(100 * $pe.Comp[$j] / $pe.VaR, 1); CompEwma = [math]::Round($pw.Comp[$j], 3) }
}
$tbl | Format-Table -AutoSize | Out-String -Width 160
'Worst 5 windows (end date, P&L, biggest legs):'
0..($k - 1) | Sort-Object { $pl[$_] } | Select-Object -First 5 | ForEach-Object { $i = $_
    $d = 0..($m - 1) | Sort-Object { $leg[$_][$i] } | Select-Object -First 3 | ForEach-Object { "$($pos[$_].Ccy.ToUpper()) $($leg[$_][$i].ToString('F3'))" }
    "{0} -> {1}: {2:F3}   {3}" -f $rows[$i].date, $rows[$i + $Horizon].date, $pl[$i], ($d -join ', ') }
