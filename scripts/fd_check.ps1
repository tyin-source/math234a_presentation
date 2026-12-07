# Numerical check of the cylinder result with a finite-volume method (Lesson 5 style:
# cell averages, fluxes through cell faces, exact discrete conservation).
# Solves (1/r)(r c_r)_r + c_zz = -(j/D) delta(x - x0) on 0<r<R, -L<z<L,
# with c = 0 on the side wall r = R and on both end caps z = +-L, source on the axis at z0 = L - eps.
# Run:  powershell -ExecutionPolicy Bypass -File scripts\fd_check.ps1
$ErrorActionPreference = 'Stop'
$out = Join-Path $PSScriptRoot '..\slides\data'
$inv = [Globalization.CultureInfo]::InvariantCulture
function F([double]$v) { $v.ToString('G8', $inv) }

$src = @"
using System;
public static class FvCyl {
  public static double[] Solve(double R, double L, int nr, double eps, int maxIt, double tol,
                               out double outflowRatio, out int iters, out double dz) {
    double dr = R / nr; int nz = (int)Math.Round(2 * L / dr); dz = 2 * L / nz;
    double[,] c = new double[nr, nz];
    double[] ri = new double[nr], re = new double[nr], rw = new double[nr];
    for (int i = 0; i < nr; i++) { ri[i] = (i + 0.5) * dr; re[i] = (i + 1) * dr; rw[i] = i * dr; }
    int ks = (int)Math.Floor((2 * L - eps) / dz); if (ks > nz - 1) ks = nz - 1;
    double Q = 1.0 / (2 * Math.PI);            // total source j/D = 1; the common factor 2*pi is dropped from all face areas
    double lam = Math.Pow(2.404825557695773 / R, 2) + Math.Pow(Math.PI / (2 * L), 2);
    double rhoJ = 1 - dr * dr * lam / 4.0;
    double omega = 2.0 / (1.0 + Math.Sqrt(1 - rhoJ * rhoJ));
    iters = 0;
    for (int it = 0; it < maxIt; it++) {
      double maxd = 0;
      for (int k = 0; k < nz; k++) for (int i = 0; i < nr; i++) {
        double aE = re[i] * dz / (i == nr - 1 ? dr / 2 : dr);
        double aW = (i == 0) ? 0.0 : rw[i] * dz / dr;
        double aN = ri[i] * dr / (k == nz - 1 ? dz / 2 : dz);
        double aS = ri[i] * dr / (k == 0 ? dz / 2 : dz);
        double cE = (i == nr - 1) ? 0.0 : c[i + 1, k], cW = (i == 0) ? 0.0 : c[i - 1, k];
        double cN = (k == nz - 1) ? 0.0 : c[i, k + 1], cS = (k == 0) ? 0.0 : c[i, k - 1];
        double q = (i == 0 && k == ks) ? Q : 0.0;
        double cnew = (aE * cE + aW * cW + aN * cN + aS * cS + q) / (aE + aW + aN + aS);
        double d = omega * (cnew - c[i, k]); c[i, k] += d; if (Math.Abs(d) > maxd) maxd = Math.Abs(d);
      }
      iters = it + 1; if (maxd < tol) break;
    }
    double outflow = 0;
    for (int k = 0; k < nz; k++) outflow += re[nr - 1] * dz / (dr / 2) * c[nr - 1, k];
    for (int i = 0; i < nr; i++) outflow += ri[i] * dr / (dz / 2) * (c[i, 0] + c[i, nz - 1]);
    outflowRatio = outflow / Q;
    double[] C = new double[nz];
    for (int k = 0; k < nz; k++) { double s = 0; for (int i = 0; i < nr; i++) s += c[i, k] * 2 * ri[i] * dr; C[k] = s / (R * R); }
    return C;
  }
}
"@
Add-Type -TypeDefinition $src -Language CSharp

$R = 10.0; $L = 40.0; $eps = 0.5
$lamFormula = $R/2.404825557695773
$rows = @('nr,h,lambda_fv,err_percent,outflow_over_source,iterations')
foreach ($nr in 10, 20, 40, 80) {
  $ratio = 0.0; $its = 0; $dz = 0.0
  $C = [FvCyl]::Solve($R, $L, $nr, $eps, 200000, 1e-13, [ref]$ratio, [ref]$its, [ref]$dz)
  $nz = $C.Length
  # least-squares slope of ln C over distance-from-pole s in [2R, 2L - 3 lambda], same window as the series fit
  $sx = 0.0; $sy = 0.0; $sxx = 0.0; $sxy = 0.0; $m = 0
  for ($k = 0; $k -lt $nz; $k++) {
    $zc = -$L + ($k + 0.5)*$dz; $s = $L - $zc
    if ($s -ge 2*$R -and $s -le 2*$L - 3*$lamFormula) { $y = [Math]::Log($C[$k]); $sx += $s; $sy += $y; $sxx += $s*$s; $sxy += $s*$y; $m++ }
  }
  $slope = ($m*$sxy - $sx*$sy)/($m*$sxx - $sx*$sx)
  $lamFv = -1/$slope
  $rows += ('{0},{1},{2},{3},{4},{5}' -f $nr, (F ($R/$nr)), (F $lamFv), (F (100*($lamFv - $lamFormula)/$lamFormula)), (F $ratio), $its)
  Write-Output ("nr = {0,3} (h = {1,5} um): lambda_FV = {2:N4} um, error vs R/2.405 = {3,7:N3} %, outflow/source = {4:N6}, iterations = {5}" -f $nr, ($R/$nr), $lamFv, (100*($lamFv - $lamFormula)/$lamFormula), $ratio, $its)
  if ($nr -eq 40) {
    $c0 = 0.0; for ($k = 0; $k -lt $nz; $k++) { $c0 += $C[$k]*$dz }; $c0 /= (2*$L)
    $prof = @('s,Cc0')
    for ($k = 0; $k -lt $nz; $k += 8) { $zc = -$L + ($k + 0.5)*$dz; $prof += ('{0},{1}' -f (F ($L - $zc)), (F ($C[$k]/$c0))) }
    [IO.File]::WriteAllLines((Join-Path $out 'fv_profile_len80.csv'), [string[]]$prof)
  }
}
[IO.File]::WriteAllLines((Join-Path $out 'fv_check.csv'), [string[]]$rows)
