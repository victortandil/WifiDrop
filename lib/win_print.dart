import 'dart:convert';
import 'dart:io';

/// Impresión en Windows con .NET (System.Drawing): sin diálogos, en la impresora elegida.
class WinPrint {
  static Future<ProcessResult> _ps(String script) async {
    final dir = await Directory.systemTemp.createTemp('wd_ps');
    final f = File('${dir.path}\\s.ps1');
    // UTF-8 con BOM: PowerShell 5 lo necesita para leer bien acentos y ñ
    await f.writeAsBytes([0xEF, 0xBB, 0xBF, ...utf8.encode(script)]);
    try {
      return await Process.run('powershell',
          ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', f.path],
          stdoutEncoding: utf8, stderrEncoding: utf8);
    } finally {
      dir.delete(recursive: true).catchError((_) => dir);
    }
  }

  static String _q(String s) => "'${s.replaceAll("'", "''")}'";

  /// Impresoras instaladas y la predeterminada.
  static Future<(List<String>, String?)> printers() async {
    if (!Platform.isWindows) return (<String>[], null);
    final r = await _ps(r'''
[Console]::OutputEncoding = [Text.Encoding]::UTF8
Add-Type -AssemblyName System.Drawing
$d = (New-Object System.Drawing.Printing.PrinterSettings).PrinterName
$l = @([System.Drawing.Printing.PrinterSettings]::InstalledPrinters)
@{ default = $d; list = $l } | ConvertTo-Json -Compress
''');
    try {
      final j = jsonDecode('${r.stdout}'.trim()) as Map;
      final list = [for (final x in (j['list'] is List ? j['list'] as List : [j['list']])) if (x != null) '$x'];
      return (list, j['default'] as String?);
    } catch (_) {
      return (<String>[], null);
    }
  }

  /// Imprime cada imagen en una hoja (ajustada, centrada y girada si es apaisada).
  /// Devuelve null si salió bien, o el error. [toFile]: para pruebas con "Microsoft Print to PDF".
  static Future<String?> printImages(List<String> files,
      {String? printer, int copies = 1, String title = 'WiFiDrop', String? toFile}) async {
    if (!Platform.isWindows) return 'Solo en Windows';
    final list = files.map(_q).join(',');
    final r = await _ps('''
\$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
\$global:wdFiles = @($list)
\$global:wdI = 0
\$doc = New-Object System.Drawing.Printing.PrintDocument
\$doc.DocumentName = ${_q(title)}
${printer == null ? '' : '\$doc.PrinterSettings.PrinterName = ${_q(printer)}'}
if (-not \$doc.PrinterSettings.IsValid) { throw 'La impresora no está disponible' }
\$doc.PrinterSettings.Copies = [int16]$copies
\$doc.PrinterSettings.Collate = \$true
${toFile == null ? '' : '\$doc.PrinterSettings.PrintToFile = \$true; \$doc.PrinterSettings.PrintFileName = ${_q(toFile)}'}
\$doc.DefaultPageSettings.Margins = New-Object System.Drawing.Printing.Margins(30, 30, 30, 30)
\$doc.PrintController = New-Object System.Drawing.Printing.StandardPrintController
\$doc.add_QueryPageSettings({
  param(\$s, \$e)
  \$img = [System.Drawing.Image]::FromFile(\$global:wdFiles[\$global:wdI])
  \$e.PageSettings.Landscape = \$img.Width -gt \$img.Height
  \$img.Dispose()
})
\$doc.add_PrintPage({
  param(\$s, \$e)
  \$img = [System.Drawing.Image]::FromFile(\$global:wdFiles[\$global:wdI])
  \$m = \$e.MarginBounds
  \$r = [Math]::Min(\$m.Width / \$img.Width, \$m.Height / \$img.Height)
  \$w = \$img.Width * \$r
  \$h = \$img.Height * \$r
  \$e.Graphics.DrawImage(\$img, [single](\$m.X + (\$m.Width - \$w) / 2), [single](\$m.Y + (\$m.Height - \$h) / 2), [single]\$w, [single]\$h)
  \$img.Dispose()
  \$global:wdI++
  \$e.HasMorePages = \$global:wdI -lt \$global:wdFiles.Count
})
\$doc.Print()
'OK'
''');
    if ('${r.stdout}'.contains('OK') && r.exitCode == 0) return null;
    final err = '${r.stderr}'.trim();
    return err.isEmpty ? 'No se pudo imprimir' : err.split('\n').first;
  }
}
