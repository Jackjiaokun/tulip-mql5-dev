//+------------------------------------------------------------------+
//| EA2027-N06 OnnxWideFeatures (ONNX slot 6 / wide features)         |
//| Serial: EA2027-N06 | Version: 1.00                                |
//| 32 hand-crafted features (multi-horizon momentum, EMA dev/slope,  |
//| RSI, MACD, Bollinger, ATR, channel position, shape) with a learned |
//| per-feature gate. Regresses tanh(forward-return/ATR/2). Trades on  |
//| |score| threshold + H4 EMA200 trend gate.                         |
//| All 32 features reproduced bit-for-bit from onnx_train_n06.py     |
//| with a 420-bar lookback and identical recursion seeds.            |
//| This is an ENVIRONMENT demo (slot 6), not a production signal.    |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>
#include <EA2027/OnnxModel.mqh>
#include <EA2027/OnnxModelDataN06.mqh>

input group "ONNX Model (slot 6)"
input bool   InpUseEmbedded = true;
input string InpModelFile = "EA2027_N06.onnx";
input double InpMinScore = 0.25;                // min |score| to trade

input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Signal"
input ENUM_TIMEFRAMES InpSignalTF = PERIOD_H1;
input bool   InpUseH4Gate = true;
input bool   InpAllowLong  = true;
input bool   InpAllowShort = true;

input group "Risk"
input double InpSlAtr   = 2.0;
input double InpTpAtr   = 3.0;
input double InpRiskPct = 1.0;
input double InpFixedLot = 0.20;
input int    InpMaxSpreadPoints = 0;

input group "Management"
input ulong  InpMagic = 20271255;
input int    InpDeviation = 30;

#define N_FEATURES    32
#define ONNX_N_OUTPUTS 1
#define FEAT_LOOKBACK  420

CTrade trade;
COnnxModel model;
datetime lastBar = 0;
double g_atr = 0.0;
int hEma200H4 = INVALID_HANDLE;

bool IsAllowedSymbol()
{
   if(InpSymbolWhitelist == "") return true;
   string parts[];
   int n = StringSplit(InpSymbolWhitelist, ',', parts);
   for(int i = 0; i < n; i++)
   {
      string s = parts[i];
      StringTrimLeft(s); StringTrimRight(s);
      if(s == "") continue;
      if(StringFind(_Symbol, s) >= 0) return true;
   }
   return false;
}

void EmaSeries(const double &x[], double &out[], const int period)
{
   int n = ArraySize(x);
   ArrayResize(out, n);
   double a = 2.0 / (period + 1.0);
   out[0] = x[0];
   for(int i = 1; i < n; i++)
      out[i] = a * x[i] + (1.0 - a) * out[i - 1];
}

void TrueRange(const double &h[], const double &l[], const double &c[], double &tr[])
{
   int n = ArraySize(c);
   ArrayResize(tr, n);
   double prev = c[0];
   for(int i = 0; i < n; i++)
   {
      tr[i] = MathMax(h[i] - l[i], MathMax(MathAbs(h[i] - prev), MathAbs(l[i] - prev)));
      prev = c[i];
   }
}

void Wilder(const double &x[], double &out[], const int period)
{
   int n = ArraySize(x);
   ArrayResize(out, n);
   out[0] = x[0];
   double a = 1.0 / period;
   for(int i = 1; i < n; i++)
      out[i] = out[i - 1] + a * (x[i] - out[i - 1]);
}

void RsiSeries(const double &c[], double &out[], const int period)
{
   int n = ArraySize(c);
   double diff[];
   ArrayResize(diff, n);
   diff[0] = 0.0;
   for(int i = 1; i < n; i++) diff[i] = c[i] - c[i - 1];
   double gain[], loss[];
   ArrayResize(gain, n); ArrayResize(loss, n);
   for(int i = 0; i < n; i++) { gain[i] = MathMax(diff[i], 0.0); loss[i] = MathMax(-diff[i], 0.0); }
   Wilder(gain, gain, period);
   Wilder(loss, loss, period);
   ArrayResize(out, n);
   for(int i = 0; i < n; i++)
   {
      double denom = gain[i] + loss[i];
      if(denom < 1e-12) { out[i] = 50.0; continue; }
      double rs = (loss[i] > 1e-12) ? gain[i] / loss[i] : 1.0;
      out[i] = 100.0 - 100.0 / (1.0 + rs);
   }
}

// Python rolling_mean/rolling_std use a cumulative-sum mean and numpy std (ddof=0).
double SMAAt(const double &x[], const int m, const int period)
{
   double s = 0.0;
   for(int i = m - period + 1; i <= m; i++) s += x[i];
   return s / period;
}

double StdAt(const double &x[], const int m, const int period, const double mean)
{
   double s = 0.0;
   for(int i = m - period + 1; i <= m; i++) { double d = x[i] - mean; s += d * d; }
   return MathSqrt(s / period);
}

double Lag(const double &arr[], const int m, const int k)
{
   return arr[m - k];
}

// Build all 32 features for the latest CLOSED bar. Sets g_atr in points.
bool BuildFeatures(float &feats[])
{
   double o[], h[], l[], c[];
   ArraySetAsSeries(o, false); ArraySetAsSeries(h, false);
   ArraySetAsSeries(l, false); ArraySetAsSeries(c, false);
   if(CopyOpen(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, o)  != FEAT_LOOKBACK) return false;
   if(CopyHigh(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, h)  != FEAT_LOOKBACK) return false;
   if(CopyLow(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, l)   != FEAT_LOOKBACK) return false;
   if(CopyClose(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, c) != FEAT_LOOKBACK) return false;

   double tr[], atr14[], atr50[], e10[], e20[], e50[], e100[], e200[], e12[], e26[], macd[], sig[], r7[], r14[];
   TrueRange(h, l, c, tr);
   Wilder(tr, atr14, 14);
   Wilder(tr, atr50, 50);
   EmaSeries(c, e10, 10);
   EmaSeries(c, e20, 20);
   EmaSeries(c, e50, 50);
   EmaSeries(c, e100, 100);
   EmaSeries(c, e200, 200);
   EmaSeries(c, e12, 12);
   EmaSeries(c, e26, 26);
   int n = ArraySize(c);
   ArrayResize(macd, n); ArrayResize(sig, n);
   for(int i = 0; i < n; i++) macd[i] = e12[i] - e26[i];
   EmaSeries(macd, sig, 9);
   RsiSeries(c, r7, 7);
   RsiSeries(c, r14, 14);

   int m = FEAT_LOOKBACK - 1;
   double a = MathMax(atr14[m], 1e-9);
   int momPeriods[6] = { 3, 5, 10, 20, 40, 60 };
   for(int j = 0; j < 6; j++)
      feats[j] = (float)((c[m] - Lag(c, m, momPeriods[j])) / a);

   feats[6]  = (float)((c[m] - e10[m]) / a);
   feats[7]  = (float)((c[m] - e20[m]) / a);
   feats[8]  = (float)((c[m] - e50[m]) / a);
   feats[9]  = (float)((c[m] - e100[m]) / a);
   feats[10] = (float)((c[m] - e200[m]) / a);
   feats[11] = (float)((e10[m]  - Lag(e10, m, 5))  / a);
   feats[12] = (float)((e20[m]  - Lag(e20, m, 5))  / a);
   feats[13] = (float)((e50[m]  - Lag(e50, m, 10)) / a);
   feats[14] = (float)((e200[m] - Lag(e200, m, 10)) / a);
   feats[15] = (float)((r7[m]  - 50.0) / 50.0);
   feats[16] = (float)((r14[m] - 50.0) / 50.0);
   feats[17] = (float)(macd[m] / a);
   feats[18] = (float)(sig[m] / a);
   feats[19] = (float)((macd[m] - sig[m]) / a);

   double sma20 = SMAAt(c, m, 20);
   double sd20  = StdAt(c, m, 20, sma20);
   double upper = sma20 + 2.0 * sd20;
   double lower = sma20 - 2.0 * sd20;
   feats[20] = (float)((c[m] - lower) / MathMax(upper - lower, 1e-9));
   feats[21] = (float)((upper - lower) / MathMax(sma20, 1e-9));
   feats[22] = (float)((c[m] - sma20) / MathMax(sd20, 1e-9));
   feats[23] = (float)(atr14[m] / c[m]);
   feats[24] = (float)(atr50[m] / c[m]);
   feats[25] = (float)(atr14[m] / MathMax(atr50[m], 1e-9));

   double hh20 = 0.0, ll20 = DBL_MAX, hh50 = 0.0, ll50 = DBL_MAX, hh100 = 0.0, ll100 = DBL_MAX;
   for(int i = m - 19;  i <= m; i++) { hh20 = MathMax(hh20, h[i]);  ll20 = MathMin(ll20, l[i]); }
   for(int i = m - 49;  i <= m; i++) { hh50 = MathMax(hh50, h[i]);  ll50 = MathMin(ll50, l[i]); }
   for(int i = m - 99;  i <= m; i++) { hh100 = MathMax(hh100, h[i]); ll100 = MathMin(ll100, l[i]); }
   feats[26] = (float)(2.0 * (c[m] - ll20)  / MathMax(hh20 - ll20, 1e-9) - 1.0);
   feats[27] = (float)(2.0 * (c[m] - ll50)  / MathMax(hh50 - ll50, 1e-9) - 1.0);
   feats[28] = (float)(2.0 * (c[m] - ll100) / MathMax(hh100 - ll100, 1e-9) - 1.0);
   feats[29] = (float)((atr14[m] - Lag(atr14, m, 10)) / MathMax(atr14[m], 1e-9));
   feats[30] = (float)((c[m] - o[m]) / a);
   feats[31] = (float)((h[m] - l[m]) / c[m] * 1000.0);
   g_atr = atr14[m] / _Point;
   return true;
}

int H4Trend()
{
   if(!InpUseH4Gate) return 1;
   double ema[], cl[];
   ArraySetAsSeries(ema, false); ArraySetAsSeries(cl, false);
   if(CopyBuffer(hEma200H4, 0, 1, 2, ema) != 2) return 0;
   if(CopyClose(_Symbol, PERIOD_H4, 1, 1, cl) != 1) return 0;
   if(cl[0] > ema[1] && ema[1] > ema[0]) return 1;
   if(cl[0] < ema[0] && ema[0] < ema[1]) return -1;
   return 0;
}

int OnInit()
{
   if(!IsAllowedSymbol())
   {
      Print("EA2027-N06: symbol '", _Symbol, "' not allowed");
      return INIT_FAILED;
   }
   if(InpMinScore <= 0.0 || InpMinScore >= 1.0 || InpSlAtr <= 0.0 || InpTpAtr <= 0.0)
      return INIT_PARAMETERS_INCORRECT;

   bool loaded = InpUseEmbedded ? model.LoadFromBuffer(gOnnxModelBytesN06) : model.Load(InpModelFile);
   if(!loaded) return INIT_FAILED;
   long ishape[2] = { 1, N_FEATURES };
   long oshape[2] = { 1, ONNX_N_OUTPUTS };
   if(!model.SetInputShape(0, ishape) || !model.SetOutputShape(0, oshape))
      return INIT_FAILED;

   if(InpUseH4Gate)
   {
      hEma200H4 = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
      if(hEma200H4 == INVALID_HANDLE)
      {
         Print("EA2027-N06: failed to create H4 EMA200 handle");
         return INIT_FAILED;
      }
   }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("EA2027-N06 OnnxWideFeatures (slot 6) ready: ", N_FEATURES,
         " features, minScore=", InpMinScore, " h4Gate=", InpUseH4Gate);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   model.Release();
   if(hEma200H4 != INVALID_HANDLE) IndicatorRelease(hEma200H4);
}

void OnTick()
{
   if(!EA_IsNewBar(_Symbol, InpSignalTF, lastBar)) return;
   if(InpMaxSpreadPoints > 0 && EA_SpreadPoints(_Symbol) > InpMaxSpreadPoints) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;

   float feats[], score[];
   ArrayResize(feats, N_FEATURES);
   ArrayResize(score, ONNX_N_OUTPUTS);
   if(!BuildFeatures(feats)) return;
   if(!model.Predict(feats, score)) return;

   int trend = H4Trend();
   if(trend == 0) return;

   double lot = (InpRiskPct > 0.0)
      ? EA_LotFromRisk(_Symbol, InpRiskPct, g_atr * InpSlAtr)
      : InpFixedLot;
   if(lot <= 0.0) return;

   double slPts = g_atr * InpSlAtr;
   double tpPts = g_atr * InpTpAtr;
   double price, sl, tp;

   if(score[0] > InpMinScore && trend > 0 && InpAllowLong)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      sl = price - slPts * _Point;
      tp = price + tpPts * _Point;
      trade.Buy(lot, _Symbol, price, sl, tp, "N06 Wide up");
   }
   else if(score[0] < -InpMinScore && trend < 0 && InpAllowShort)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      sl = price + slPts * _Point;
      tp = price - tpPts * _Point;
      trade.Sell(lot, _Symbol, price, sl, tp, "N06 Wide down");
   }
}
