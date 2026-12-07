# Generates the CSV data behind the figures in slides/main.tex.
# Run from anywhere:  powershell -ExecutionPolicy Bypass -File scripts\make_data.ps1
# All formulas are from Datta, Ghosh & Kondev, eLife 11:e71365 (2022), Eqs. 5-6 and A2.
# Units: lengths in micrometres, D = 1 um^2/s, source strength j/D = 1 (it cancels after dividing by c0).
$ErrorActionPreference = 'Stop'
$out = Join-Path $PSScriptRoot '..\slides\data'
New-Item -ItemType Directory -Force $out | Out-Null
$inv = [Globalization.CultureInfo]::InvariantCulture
function F([double]$v) { $v.ToString('G8', $inv) }
function Save($name, $lines) { [IO.File]::WriteAllLines((Join-Path $out $name), [string[]]$lines) }

# ---------- Bessel helpers ----------
function J0s([double]$x) { $s = 0.0; $t = 1.0; for ($m = 0; $m -lt 80; $m++) { if ($m -gt 0) { $t *= -($x/2)*($x/2)/($m*$m) }; $s += $t }; $s }
function J1s([double]$x) { $s = 0.0; $t = $x/2; for ($m = 0; $m -lt 80; $m++) { if ($m -gt 0) { $t *= -($x/2)*($x/2)/($m*($m+1)) }; $s += $t }; $s }
$NZ = 200
$xs = New-Object double[] $NZ
$j1z = New-Object double[] $NZ
for ($n = 1; $n -le $NZ; $n++) {
  $beta = ($n - 0.25)*[Math]::PI
  $x = $beta + 1/(8*$beta) - 31/(384*[Math]::Pow($beta,3)) + 3779/(15360*[Math]::Pow($beta,5))
  if ($x -lt 25) { for ($it = 0; $it -lt 8; $it++) { $x = $x + (J0s $x)/(J1s $x) }; $j1 = J1s $x }
  else { $j1 = [Math]::Pow(-1, $n+1)*[Math]::Sqrt(2/([Math]::PI*$x)) }
  $xs[$n-1] = $x; $j1z[$n-1] = $j1
}
$x01 = $xs[0]
Write-Output ("J0 zeros: {0:N6}, {1:N6}, {2:N6}" -f $xs[0], $xs[1], $xs[2])

# ---------- Sphere: method of images, cross-section average (Eq. 5) over c0 (Eq. 6); eps = 0.05 R ----------
foreach ($Rad in 5, 10, 20) {
  $bb = 0.95*$Rad; $aa = $Rad*$Rad/$bb
  $c0 = (1/(8*[Math]::PI*$Rad))*(1 - $bb*$bb/($Rad*$Rad))
  $lines = @('z,zR,Cc0')
  for ($i = 0; $i -le 400; $i++) {
    $u = -0.995 + 1.99*$i/400
    $pre = 2/(4*[Math]::PI*$Rad*(1-$u*$u))
    $t1 = [Math]::Sqrt(1-$u*$u+($u-$bb/$Rad)*($u-$bb/$Rad)) - [Math]::Abs($u-$bb/$Rad)
    $t2 = [Math]::Sqrt(1-$u*$u+($u-$aa/$Rad)*($u-$aa/$Rad)) - [Math]::Abs($u-$aa/$Rad)
    $C = $pre*($t1 - ($aa/$Rad)*$t2)
    $lines += ('{0},{1},{2}' -f (F ($u*$Rad)), (F $u), (F ($C/$c0)))
  }
  Save "sphere_R$Rad.csv" $lines
}
Write-Output "sphere data written (R = 5, 10, 20 um)"

# ---------- Cylinder: Bessel series (Eq. A2), R = 10 um, eps = 0.05 R, absorbing side wall and end caps ----------
$Rc = 10.0; $epsC = 0.05*$Rc
function CylC([double]$zz, [double]$Lh, [double]$phi) {
  $z0 = $Lh - $epsC; $C = 0.0
  for ($n = 0; $n -lt $NZ; $n++) {
    $xn = $xs[$n]; $kap = [Math]::Sqrt($xn*$xn + $phi*$phi)/$Rc
    $coef = 2.0/([Math]::PI*$Rc*$Rc*$xn*$j1z[$n])/$kap
    if ($zz -le $z0) { $dd = $z0 - $zz; $a = $kap*($Lh - $z0); $b = $kap*($Lh + $zz) }
    else { $dd = $zz - $z0; $a = $kap*($Lh - $zz); $b = $kap*($Lh + $z0) }
    $c2 = 2*$kap*$Lh
    $C += $coef*0.5*[Math]::Exp(-$kap*$dd)*(1-[Math]::Exp(-2*$a))*(1-[Math]::Exp(-2*$b))/(1-[Math]::Exp(-2*$c2))
  }
  $C
}
$fitRows = @('total_length,lambda_fit,lambda_formula')
foreach ($Lh in 20.0, 30.0, 40.0) {
  $ss = @(); $cc = @()
  $ns = [int](2*$Lh/0.1)
  for ($i = 0; $i -le $ns; $i++) {
    $s = 0.1*$i
    if ($i -eq 0 -or $i -eq $ns) { $C = 0.0 } else { $C = CylC ($Lh - $s) $Lh 0.0 }
    $ss += $s; $cc += $C
  }
  $int = 0.0; for ($i = 1; $i -le $ns; $i++) { $int += 0.5*($cc[$i]+$cc[$i-1])*0.1 }
  $c0 = $int/(2*$Lh)
  $lines = @('s,Cc0')
  for ($i = 1; $i -lt $ns; $i++) { $lines += ('{0},{1}' -f (F $ss[$i]), (F ($cc[$i]/$c0))) }
  Save ("cyl_len{0}.csv" -f [int](2*$Lh)) $lines
  # least-squares slope of ln C over s in [2R, 2L - 3 lambda] (away from the source and from the far cap)
  $sx = 0.0; $sy = 0.0; $sxx = 0.0; $sxy = 0.0; $m = 0
  for ($i = 1; $i -lt $ns; $i++) { if ($ss[$i] -ge 2*$Rc -and $ss[$i] -le 2*$Lh - 3*$Rc/$x01) { $y = [Math]::Log($cc[$i]); $sx += $ss[$i]; $sy += $y; $sxx += $ss[$i]*$ss[$i]; $sxy += $ss[$i]*$y; $m++ } }
  $slope = ($m*$sxy - $sx*$sy)/($m*$sxx - $sx*$sx)
  $fitRows += ('{0},{1},{2}' -f [int](2*$Lh), (F (-1/$slope)), (F ($Rc/$x01)))
  Write-Output ("cylinder 2L = {0} um: fitted lambda = {1:N4} um (R/2.405 = {2:N4})" -f [int](2*$Lh), (-1/$slope), ($Rc/$x01))
  if ($Lh -eq 40.0) {
    $iref = [int](25/0.1); $Cref = $cc[$iref]/$c0
    $ref = @('s,Cc0'); foreach ($s in 8.0, 70.0) { $ref += ('{0},{1}' -f (F $s), (F ($Cref*[Math]::Exp(-($x01/$Rc)*($s-25))))) }
    Save 'cyl_ref.csv' $ref
  }
}
Save 'cyl_fit.csv' $fitRows

# ---------- Accuracy of the single-mode result: local decay length vs distance d from the source ----------
$acc = @('phi,dR,local_over_formula')
foreach ($phi in 0.0, 2.405, 5.0) {
  $lamF = $Rc/[Math]::Sqrt($x01*$x01 + $phi*$phi)
  foreach ($dR in 0.5, 1.0, 2.0, 3.0) {
    $z = (40.0 - $epsC) - $dR*$Rc; $h = 1e-3
    $lamLoc = 2*$h/([Math]::Log((CylC ($z+$h) 40.0 $phi)) - [Math]::Log((CylC ($z-$h) 40.0 $phi)))
    $acc += ('{0},{1},{2}' -f $phi, $dR, (F ($lamLoc/$lamF)))
    Write-Output ("phi = {0}, d = {1} R: local lambda / formula = {2:N4}" -f $phi, $dR, ($lamLoc/$lamF))
  }
}
Save 'accuracy.csv' $acc

# ---------- Extension: lambda(R) with bulk decay, sqrt(D tau) = 1, 10, 60 um, and no decay ----------
$lines = @('R,laminf,lam60,lam10,lam1')
for ($i = 0; $i -le 200; $i++) {
  $Rv = [Math]::Pow(10, -1 + 3*$i/200)
  $row = @((F $Rv), (F ($Rv/$x01)))
  foreach ($ell in 60.0, 10.0, 1.0) { $row += (F ($Rv/[Math]::Sqrt($x01*$x01 + ($Rv/$ell)*($Rv/$ell)))) }
  $lines += ($row -join ',')
}
Save 'lambda_R.csv' $lines
Write-Output "lambda(R) data written"
