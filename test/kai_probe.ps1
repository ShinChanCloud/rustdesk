# Another application: writes every key it receives to a file.
param([string]$File)
Add-Type -AssemblyName System.Windows.Forms
$f = New-Object Windows.Forms.Form
$f.Text = 'KaiProbe'; $f.StartPosition = 'Manual'; $f.Left = 1450; $f.Top = 750; $f.Width = 420; $f.Height = 220; $f.TopMost = $true
$t = New-Object Windows.Forms.TextBox; $t.Dock = 'Fill'; $t.Multiline = $true; $f.Controls.Add($t)
$t.Add_KeyDown({ [IO.File]::AppendAllText($File, "$($_.KeyCode)`n") })
[Windows.Forms.Application]::Run($f)
