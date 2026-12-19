# Aplicador da tradução PT-BR de Robotrek.
# Lê a ROM original do usuário, confere se é a correta e aplica o patch Robotrek_PTBR.bps.
param([string]$RomPath = "")

$ErrorActionPreference = "Stop"
$Host.UI.RawUI.WindowTitle = "Robotrek PT-BR - Aplicar traducao"

$code = @"
using System;
using System.IO;
using System.Text;
using System.Collections.Generic;

public static class RobotrekPatcher
{
    static uint[] table;
    public static uint Crc32(byte[] d, int off, int len)
    {
        if (table == null)
        {
            table = new uint[256];
            for (uint i = 0; i < 256; i++)
            {
                uint c = i;
                for (int k = 0; k < 8; k++) c = (c & 1) != 0 ? 0xEDB88320u ^ (c >> 1) : c >> 1;
                table[i] = c;
            }
        }
        uint crc = 0xFFFFFFFFu;
        for (int i = off; i < off + len; i++) crc = table[(crc ^ d[i]) & 0xFF] ^ (crc >> 8);
        return crc ^ 0xFFFFFFFFu;
    }

    // ---------- QuintetLZ (descompressao dos graficos da ROM original) ----------
    class Bits
    {
        byte[] d; public int pos; int flag = 128;
        public Bits(byte[] data, int p) { d = data; pos = p; }
        int At(int i) { return i < d.Length ? d[i] : 0; }
        public int Short() { int v = At(pos) | (At(pos + 1) << 8); pos += 2; return v; }
        public bool Bit()
        {
            int s = At(pos) & flag; flag >>= 1;
            if (flag == 0) { flag = 128; pos++; }
            return s != 0;
        }
        public int Byte()
        {
            int s = At(pos++);
            if (flag != 128)
            {
                s = (s << 8) | At(pos);
                for (int x = flag; x > 0; x >>= 1) s >>= 1;
            }
            return s & 255;
        }
        public int Nibble()
        {
            int s = At(pos);
            if (flag == 8) { flag = 128; pos++; }
            else
            {
                int bitPos = -4;
                while (flag != 0) { flag >>= 1; bitPos++; }
                if (bitPos < 0) { pos++; s = (s << 8) | At(pos); bitPos += 8; }
                s >>= bitPos;
                flag = 1 << (bitPos - 1);
            }
            return s & 15;
        }
    }

    static byte[] Expand(byte[] src, int p)
    {
        Bits b = new Bits(src, p);
        byte[] dict = new byte[256];
        for (int i = 0; i < 256; i++) dict[i] = 32;
        int dp = 239, o = 0;
        int len = b.Short();
        if ((len & 0x8000) != 0) len = 65536 - len;
        byte[] outb = new byte[len];
        while (b.pos < src.Length && o < len)
        {
            if (b.Bit())
            {
                byte v = (byte)b.Byte();
                outb[o++] = v; dict[dp] = v; dp = (dp + 1) & 255;
            }
            else
            {
                int w = b.Byte(); int n = b.Nibble() + 2;
                while (n-- > 0)
                {
                    byte v = dict[w]; w = (w + 1) & 255;
                    if (o < len) outb[o++] = v;
                    dict[dp] = v; dp = (dp + 1) & 255;
                }
            }
        }
        if (o < len) { byte[] t = new byte[o]; Array.Copy(outb, t, o); return t; }
        return outb;
    }

    // ---------- BPS ----------
    static long Dec(byte[] d, ref int p)
    {
        long n = 0, s = 1;
        while (true)
        {
            int x = d[p++];
            n += (x & 0x7F) * s;
            if ((x & 0x80) != 0) return n;
            s <<= 7; n += s;
        }
    }

    public static byte[] Apply(byte[] rom, byte[] patch)
    {
        if (patch.Length < 16 || patch[0] != 'B' || patch[1] != 'P' || patch[2] != 'S' || patch[3] != '1')
            throw new Exception("O arquivo de patch nao e um BPS valido.");
        if (Crc32(patch, 0, patch.Length - 4) != BitConverter.ToUInt32(patch, patch.Length - 4))
            throw new Exception("O arquivo de patch esta corrompido (baixe de novo).");
        int p = 4;
        long ss = Dec(patch, ref p); long ts = Dec(patch, ref p); long ms = Dec(patch, ref p);
        string meta = Encoding.ASCII.GetString(patch, p, (int)ms); p += (int)ms;

        // monta a base: ROM original + graficos descomprimidos dela mesma
        MemoryStream pool = new MemoryStream();
        pool.Write(rom, 0, rom.Length);
        int k = meta.IndexOf("quintetlz=");
        if (k >= 0)
        {
            foreach (string h in meta.Substring(k + 10).Split(','))
            {
                if (h.Trim().Length == 0) continue;
                byte[] e = Expand(rom, Convert.ToInt32(h.Trim(), 16));
                pool.Write(e, 0, e.Length);
            }
        }
        byte[] src = pool.ToArray();
        if (src.Length != ss || Crc32(src, 0, src.Length) != BitConverter.ToUInt32(patch, patch.Length - 12))
            throw new Exception("A ROM nao corresponde ao patch.");

        byte[] o = new byte[ts]; int op = 0; long sr = 0, tr = 0; int end = patch.Length - 12;
        while (p < end)
        {
            long d = Dec(patch, ref p); int act = (int)(d & 3); int L = (int)(d >> 2) + 1;
            if (act == 0) { Array.Copy(src, op, o, op, L); op += L; }
            else if (act == 1) { Array.Copy(patch, p, o, op, L); p += L; op += L; }
            else
            {
                long v = Dec(patch, ref p); v = ((v & 1) != 0 ? -1 : 1) * (v >> 1);
                if (act == 2) { sr += v; Array.Copy(src, sr, o, op, L); sr += L; op += L; }
                else { tr += v; for (int i = 0; i < L; i++) o[op++] = o[tr++]; }
            }
        }
        if (Crc32(o, 0, o.Length) != BitConverter.ToUInt32(patch, patch.Length - 8))
            throw new Exception("O resultado ficou diferente do esperado (CRC). Nada foi salvo.");
        return o;
    }
}
"@
Add-Type -TypeDefinition $code -Language CSharp

$ROM_SIZE = 1572864
$ROM_CRC  = [uint32]"0x7AD4AADC"
$base = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$patchFile = Join-Path $base "Robotrek_PTBR.bps"

function Write-Ok($t)   { Write-Host $t -ForegroundColor Green }
function Write-Erro($t) { Write-Host $t -ForegroundColor Red }

function Read-Rom($path) {
    $d = [IO.File]::ReadAllBytes($path)
    if ($d.Length -eq $ROM_SIZE + 512) {   # ROM com cabeçalho de copiadora (512 bytes)
        $t = New-Object byte[] $ROM_SIZE
        [Array]::Copy($d, 512, $t, 0, $ROM_SIZE)
        $d = $t
    }
    return ,$d
}

function Test-Rom($d) {
    return ($d.Length -eq $ROM_SIZE) -and ([RobotrekPatcher]::Crc32($d, 0, $d.Length) -eq $ROM_CRC)
}

Write-Host ""
Write-Host "  ROBOTREK - Tradução PT-BR" -ForegroundColor Cyan
Write-Host "  -------------------------"
Write-Host ""

if (-not (Test-Path -LiteralPath $patchFile)) {
    Write-Erro "Não encontrei o arquivo Robotrek_PTBR.bps nesta pasta."
    exit 1
}

# 1) achar a ROM: arrastada para o .bat, na pasta, ou escolhida na janela
$rom = $null
if ($RomPath -and (Test-Path -LiteralPath $RomPath)) {
    $rom = $RomPath
} else {
    foreach ($f in Get-ChildItem -LiteralPath $base -File | Where-Object { $_.Extension -match '^\.(sfc|smc|swc|fig)$' }) {
        if ($f.Length -ne $ROM_SIZE -and $f.Length -ne $ROM_SIZE + 512) { continue }
        if (Test-Rom (Read-Rom $f.FullName)) { $rom = $f.FullName; break }
    }
    if (-not $rom) {
        Write-Host "Escolha a ROM original do Robotrek (USA) na janela que abriu..."
        Add-Type -AssemblyName System.Windows.Forms
        $dlg = New-Object System.Windows.Forms.OpenFileDialog
        $dlg.Title = "Escolha a ROM original: Robotrek (USA)"
        $dlg.Filter = "ROM de Super Nintendo (*.sfc;*.smc)|*.sfc;*.smc;*.swc;*.fig|Todos os arquivos (*.*)|*.*"
        if ($dlg.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { Write-Erro "Nenhuma ROM escolhida."; exit 1 }
        $rom = $dlg.FileName
    }
}

Write-Host "ROM: $rom"

# 2) conferir a ROM
$data = Read-Rom $rom
if (-not (Test-Rom $data)) {
    $crc = "{0:X8}" -f [RobotrekPatcher]::Crc32($data, 0, $data.Length)
    Write-Erro ""
    Write-Erro "Essa ROM não é a correta."
    Write-Host "  Tamanho encontrado: $($data.Length) bytes  (esperado: 1.572.864)"
    Write-Host "  CRC32 encontrado:   $crc  (esperado: 7AD4AADC)"
    Write-Host ""
    Write-Host "Use a ROM original americana, sem modificações: Robotrek (USA)."
    Write-Host "Se ela estiver dentro de um .zip, extraia antes."
    exit 1
}
Write-Ok "ROM original conferida (CRC32 7AD4AADC)."

# 3) aplicar
Write-Host "Aplicando a tradução..."
$out = [RobotrekPatcher]::Apply($data, [IO.File]::ReadAllBytes($patchFile))
$dest = Join-Path (Split-Path -Parent $rom) "Robotrek (USA) PT-BR.sfc"
if (Test-Path -LiteralPath $dest) {
    $dest = Join-Path (Split-Path -Parent $rom) ("Robotrek (USA) PT-BR " + (Get-Date -Format "yyyy-MM-dd HH-mm-ss") + ".sfc")
}
[IO.File]::WriteAllBytes($dest, $out)
Write-Host ""
Write-Ok "Pronto! ROM traduzida criada:"
Write-Ok "  $dest"
Write-Host "A ROM original não foi alterada."
exit 0
