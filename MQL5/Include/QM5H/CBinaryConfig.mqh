//+------------------------------------------------------------------+
//|                                                CBinaryConfig.mqh |
//|   QM5H Quant Hybrid - 128B Binary Preset & QBC1 Bytecode Loader  |
//+------------------------------------------------------------------+
#ifndef __QM5H_CBINARYCONFIG_MQH__
#define __QM5H_CBINARYCONFIG_MQH__

struct SBinaryPreset
  {
   ushort   version;
   ushort   flags;
   ulong    magic_number;
   double   hurst_trend_th;
   double   hurst_mr_th;
   double   kalman_q_pos;
   double   kalman_q_vel;
   double   kalman_r_obs;
   double   ewma_lambda;
   double   target_ann_vol;
   double   kelly_fraction;
   double   single_rr_ratio;
   double   single_be_trigger_r;
   double   single_be_lock_r;
   double   ou_halflife_min_bars;
   double   ou_halflife_max_bars;
   double   dca_z_entry;
   double   dca_z_step;
   double   dca_lot_mult;
   double   dca_skew_gamma;
   double   hard_equity_cut_pct;
   double   max_spread_points;
   uchar    max_dca_layers;
   uchar    cooldown_bars;
   uchar    session_start_hour;
   uchar    session_end_hour;
   ulong    gate_required_mask;
   uint     crc32;
  };

enum ENUM_QM5H_FEATURE
  {
   FEAT_HURST           = 0,
   FEAT_VAR_RATIO       = 1,
   FEAT_KALMAN_VEL_NORM = 2,
   FEAT_Z_SCORE         = 3,
   FEAT_OU_HALFLIFE     = 4,
   FEAT_EWMA_VOL        = 5,
   FEAT_EQUITY_DD_PCT   = 6
  };

class CBinaryConfig
  {
private:
   SBinaryPreset m_preset;
   string        m_symbol;
   uchar         m_qbc_code[];
   int           m_qbc_len;
   ushort        m_qbc_crc16;
   bool          m_preset_loaded;
   bool          m_qbc_loaded;

   uint ReadU32LE(const uchar &b[], const int off) const
     {
      return ((uint)b[off]) |
             (((uint)b[off + 1]) << 8) |
             (((uint)b[off + 2]) << 16) |
             (((uint)b[off + 3]) << 24);
     }

   ushort ReadU16LE(const uchar &b[], const int off) const
     {
      return (ushort)(((uint)b[off]) | (((uint)b[off + 1]) << 8));
     }

   ulong ReadU64LE(const uchar &b[], const int off) const
     {
      ulong lo = (ulong)ReadU32LE(b, off);
      ulong hi = (ulong)ReadU32LE(b, off + 4);
      return lo | (hi << 32);
     }

   double DecodeIEEE754F32(const uint u) const
     {
      if((u & (uint)0x7FFFFFFF) == 0)
         return 0.0;
      int sign = ((u & (uint)0x80000000) != 0) ? -1 : 1;
      int exp  = (int)((u >> 23) & (uint)0xFF);
      uint frac = (u & (uint)0x007FFFFF);
      if(exp == 255)
         return 0.0; // NaN/Inf guarded
      if(exp == 0)
         return sign * ((double)frac / 8388608.0) * MathPow(2.0, -126.0);
      double mantissa = 1.0 + ((double)frac / 8388608.0);
      return sign * mantissa * MathPow(2.0, (double)(exp - 127));
     }

   double ReadF32LE(const uchar &b[], const int off) const
     {
      return DecodeIEEE754F32(ReadU32LE(b, off));
     }

   uint CalcCRC32(const uchar &data[], const int len) const
     {
      uint crc = (uint)0xFFFFFFFF;
      for(int i = 0; i < len; i++)
        {
         crc ^= (uint)data[i];
         for(int bit = 0; bit < 8; bit++)
           {
            if((crc & (uint)1) != 0)
               crc = (crc >> 1) ^ (uint)0xEDB88320;
            else
               crc >>= 1;
           }
        }
      return (crc ^ (uint)0xFFFFFFFF);
     }

   ushort CalcCRC16CCITT(const uchar &data[], const int len) const
     {
      uint crc = (uint)0xFFFF;
      for(int i = 0; i < len; i++)
        {
         crc ^= ((uint)data[i]) << 8;
         for(int bit = 0; bit < 8; bit++)
           {
            if((crc & (uint)0x8000) != 0)
               crc = ((crc << 1) ^ (uint)0x1021) & (uint)0xFFFF;
            else
               crc = (crc << 1) & (uint)0xFFFF;
           }
        }
      return (ushort)crc;
     }

public:
   CBinaryConfig(void)
     {
      m_qbc_len       = 0;
      m_qbc_crc16     = 0;
      m_preset_loaded = false;
      m_qbc_loaded    = false;
     }

   void InitDefaults(const string sym)
     {
      ZeroMemory(m_preset);
      m_symbol                      = sym;
      m_preset.version              = 0x0100;
      m_preset.flags                = 0x001F;
      m_preset.magic_number         = 20261128;
      m_preset.hurst_trend_th       = 0.55;
      m_preset.hurst_mr_th          = 0.45;
      m_preset.kalman_q_pos         = 0.01;
      m_preset.kalman_q_vel         = 0.001;
      m_preset.kalman_r_obs         = 0.50;
      m_preset.ewma_lambda          = 0.94;
      m_preset.target_ann_vol       = 0.15;
      m_preset.kelly_fraction       = 0.25;
      m_preset.single_rr_ratio      = 3.0;
      m_preset.single_be_trigger_r  = 1.2;
      m_preset.single_be_lock_r     = 0.1;
      m_preset.ou_halflife_min_bars = 4.0;
      m_preset.ou_halflife_max_bars = 48.0;
      m_preset.dca_z_entry          = 1.75;
      m_preset.dca_z_step           = 0.75;
      m_preset.dca_lot_mult         = 1.35;
      m_preset.dca_skew_gamma       = 0.18;
      m_preset.hard_equity_cut_pct  = 12.0;
      m_preset.max_spread_points    = 35.0;
      m_preset.max_dca_layers       = 5;
      m_preset.cooldown_bars        = 5;
      m_preset.session_start_hour   = 13;
      m_preset.session_end_hour     = 23;
      m_preset.gate_required_mask   = (ulong)0x00000000000000FF;
      m_preset.crc32                = 0;
     }

   bool LoadPreset(const string relPath)
     {
      int h = FileOpen(relPath, FILE_READ | FILE_BIN);
      if(h == INVALID_HANDLE)
        {
         PrintFormat("[CBinaryConfig] Failed to open preset '%s', err=%d", relPath, GetLastError());
         return false;
        }
      ulong sz = FileSize(h);
      if(sz != 128)
        {
         PrintFormat("[CBinaryConfig] Invalid preset size=%I64u (expected 128B)", sz);
         FileClose(h);
         return false;
        }
      uchar raw[];
      ArrayResize(raw, 128);
      uint readBytes = FileReadArray(h, raw, 0, 128);
      FileClose(h);
      if(readBytes != 128)
         return false;

      if(raw[0] != 'Q' || raw[1] != 'M' || raw[2] != '5' || raw[3] != 'H')
        {
         Print("[CBinaryConfig] Invalid magic header (expected QM5H)");
         return false;
        }

      uint crcFile = ReadU32LE(raw, 0x7C);
      uint crcCalc = CalcCRC32(raw, 124);
      if(crcFile != crcCalc)
        {
         PrintFormat("[CBinaryConfig] CRC32 mismatch: file=0x%08X calc=0x%08X", crcFile, crcCalc);
         return false;
        }

      m_preset.version = ReadU16LE(raw, 0x04);
      if(m_preset.version != 0x0100)
        {
         PrintFormat("[CBinaryConfig] Unsupported preset version=0x%04X", m_preset.version);
         return false;
        }
      m_preset.flags = ReadU16LE(raw, 0x06);

      string sym = "";
      for(int i = 0; i < 8; i++)
        {
         if(raw[0x08 + i] == 0)
            break;
         sym += ShortToString((ushort)raw[0x08 + i]);
        }
      m_symbol                      = sym;
      m_preset.magic_number         = (ulong)ReadU32LE(raw, 0x10);
      m_preset.hurst_trend_th       = ReadF32LE(raw, 0x14);
      m_preset.hurst_mr_th          = ReadF32LE(raw, 0x18);
      m_preset.kalman_q_pos         = ReadF32LE(raw, 0x1C);
      m_preset.kalman_q_vel         = ReadF32LE(raw, 0x20);
      m_preset.kalman_r_obs         = ReadF32LE(raw, 0x24);
      m_preset.ewma_lambda          = ReadF32LE(raw, 0x28);
      m_preset.target_ann_vol       = ReadF32LE(raw, 0x2C);
      m_preset.kelly_fraction       = ReadF32LE(raw, 0x30);
      m_preset.single_rr_ratio      = ReadF32LE(raw, 0x34);
      m_preset.single_be_trigger_r  = ReadF32LE(raw, 0x38);
      m_preset.single_be_lock_r     = ReadF32LE(raw, 0x3C);
      m_preset.ou_halflife_min_bars = ReadF32LE(raw, 0x40);
      m_preset.ou_halflife_max_bars = ReadF32LE(raw, 0x44);
      m_preset.dca_z_entry          = ReadF32LE(raw, 0x48);
      m_preset.dca_z_step           = ReadF32LE(raw, 0x4C);
      m_preset.dca_lot_mult         = ReadF32LE(raw, 0x50);
      m_preset.dca_skew_gamma       = ReadF32LE(raw, 0x54);
      m_preset.hard_equity_cut_pct  = ReadF32LE(raw, 0x58);
      m_preset.max_spread_points    = ReadF32LE(raw, 0x5C);
      m_preset.max_dca_layers       = raw[0x60];
      m_preset.cooldown_bars        = raw[0x61];
      m_preset.session_start_hour   = raw[0x62];
      m_preset.session_end_hour     = raw[0x63];
      m_preset.gate_required_mask   = ReadU64LE(raw, 0x64);
      m_preset.crc32                = crcFile;
      m_preset_loaded               = true;

      PrintFormat("[CBinaryConfig] Loaded '%s' OK | Sym=%s | Magic=%I64u | CRC32=0x%08X",
                  relPath, m_symbol, m_preset.magic_number, crcFile);
      return true;
     }

   bool LoadBytecode(const string relPath)
     {
      int h = FileOpen(relPath, FILE_READ | FILE_BIN);
      if(h == INVALID_HANDLE)
        {
         PrintFormat("[CBinaryConfig] Failed to open QBC '%s', err=%d", relPath, GetLastError());
         return false;
        }
      int sz = (int)FileSize(h);
      if(sz < 9 || sz > 4096)
        {
         PrintFormat("[CBinaryConfig] Invalid QBC file size=%d", sz);
         FileClose(h);
         return false;
        }
      uchar raw[];
      ArrayResize(raw, sz);
      int readBytes = (int)FileReadArray(h, raw, 0, sz);
      FileClose(h);
      if(readBytes != sz)
         return false;

      if(raw[0] != 'Q' || raw[1] != 'B' || raw[2] != 'C' || raw[3] != '1')
        {
         Print("[CBinaryConfig] Invalid QBC magic (expected QBC1)");
         return false;
        }
      ushort codeLen = ReadU16LE(raw, 4);
      ushort crcFile = ReadU16LE(raw, 6);
      if((int)codeLen + 8 != sz)
        {
         PrintFormat("[CBinaryConfig] QBC length mismatch: header=%u file=%d", codeLen, sz);
         return false;
        }
      ArrayResize(m_qbc_code, (int)codeLen);
      for(int i = 0; i < (int)codeLen; i++)
         m_qbc_code[i] = raw[8 + i];

      ushort crcCalc = CalcCRC16CCITT(m_qbc_code, (int)codeLen);
      if(crcCalc != crcFile)
        {
         PrintFormat("[CBinaryConfig] QBC CRC16 mismatch: file=0x%04X calc=0x%04X", crcFile, crcCalc);
         return false;
        }
      m_qbc_len    = (int)codeLen;
      m_qbc_crc16  = crcFile;
      m_qbc_loaded = true;
      PrintFormat("[CBinaryConfig] Loaded QBC1 '%s' OK | codeLen=%dB | CRC16=0x%04X",
                  relPath, m_qbc_len, m_qbc_crc16);
      return true;
     }

   const SBinaryPreset Preset(void) const { return m_preset; }
   string SymbolName(void) const { return m_symbol; }
   void OverrideSymbolIfEmpty(const string sym)
     {
      if(m_symbol == "")
         m_symbol = sym;
     }
   bool IsPresetLoaded(void)   const { return m_preset_loaded; }
   bool IsBytecodeLoaded(void) const { return m_qbc_loaded; }
   int  BytecodeLength(void)   const { return m_qbc_len; }
   void GetBytecode(uchar &out[]) const
     {
      ArrayResize(out, m_qbc_len);
      for(int i = 0; i < m_qbc_len; i++)
         out[i] = m_qbc_code[i];
     }

   uint ReadCodeU32LE(const int pc) const
     {
      return ReadU32LE(m_qbc_code, pc);
     }

   short ReadCodeI16LE(const int pc) const
     {
      return (short)ReadU16LE(m_qbc_code, pc);
     }

   double ReadCodeF32LE(const int pc) const
     {
      return ReadF32LE(m_qbc_code, pc);
     }

   uchar ReadCodeU8(const int pc) const
     {
      return m_qbc_code[pc];
     }
  };

#endif // __QM5H_CBINARYCONFIG_MQH__
