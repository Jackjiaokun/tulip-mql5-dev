//+------------------------------------------------------------------+
//| EA2027-N03 OnnxSequenceCNN (ONNX slot 3 / sequence model)         |
//| Serial: EA2027-N03 | Version: 1.00                                |
//| A 1D-CNN reads a 32-bar window (4 channels/bar) and outputs a      |
//| sigmoid probability of an up move. Trades fire when P(up) crosses  |
//| a threshold AND the H4 EMA200 trend gate agrees.                   |
//| Channels reproduced point-wise from onnx_train_n03.py:              |
//|   body_atr, range_atr, rsi_dev, pos20.                             |
//| This is an ENVIRONMENT demo (slot 3), not a production signal.     |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>
#include <EA2027/OnnxModel.mqh>
#include <EA2027/OnnxModelDataN03.mqh>

input group "ONNX Model (slot 3)"
input bool   InpUseEmbedded = true;
input string InpModelFile = "EA2027_N03.onnx";
input double InpBuyProb  = 0.55;                // P(up) above this -> long
input double InpSellProb = 0.45;                // P(up) below this -> short

input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Signal"
input ENUM_TIMEFRAMES InpSignalTF = PERIOD_H1;   // must match training timeframe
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
input ulong  InpMagic = 20271252;
input int    InpDeviation = 30;

#define SEQ_LEN       32
#define N_CHANNELS    4
#define SEQ_INPUTS    (SEQ_LEN * N_CHANNELS)   // 128 floats, time-ordered
#define ONNX_N_OUTPUTS 1
#define FEAT_LOOKBACK  360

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

// Build the flattened [SEQ_LEN, N_CHANNELS] sequence for the latest CLOSED bar.
// Layout: for t = 0..SEQ_LEN-1 in time order, 4 channels each.
// Sets g_atr in points for risk management.
bool BuildSequence(float &seq[])
{
   double o[], h[], l[], c[];
   ArraySetAsSeries(o, false); ArraySetAsSeries(h, false);
   ArraySetAsSeries(l, false); ArraySetAsSeries(c, false);
   if(CopyOpen(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, o)  != FEAT_LOOKBACK) return false;
   if(CopyHigh(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, h)  != FEAT_LOOKBACK) return false;
   if(CopyLow(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, l)   != FEAT_LOOKBACK) return false;
   if(CopyClose(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, c) != FEAT_LOOKBACK) return false;

   double tr[], atr[], r14[];
   TrueRange(h, l, c, tr);
   Wilder(tr, atr, 14);
   RsiSeries(c, r14, 14);

   int m = FEAT_LOOKBACK - 1;                  // latest closed bar
   for(int k = 0; k < SEQ_LEN; k++)
   {
      int i = m - (SEQ_LEN - 1) + k;           // time order: oldest -> newest
      double a = MathMax(atr[i], 1e-9);
      double hh = 0.0, ll = DBL_MAX;
      for(int j = i - 19; j <= i; j++) { hh = MathMax(hh, h[j]); ll = MathMin(ll, l[j]); }
      double span = MathMax(hh - ll, 1e-9);
      int base = k * N_CHANNELS;
      seq[base + 0] = (float)((c[i] - o[i]) / a);
      seq[base + 1] = (float)((h[i] - l[i]) / a);
      seq[base + 2] = (float)((r14[i] - 50.0) / 50.0);
      seq[base + 3] = (float)(2.0 * (c[i] - ll) / span - 1.0);
   }
   g_atr = atr[m] / _Point;
   return true;
}

// H4 trend gate: +1 up, -1 down, 0 neutral (closed H4 bars).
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
      Print("EA2027-N03: symbol '", _Symbol, "' not allowed");
      return INIT_FAILED;
   }
   if(InpBuyProb <= 0.5 || InpBuyProb >= 1.0 || InpSellProb >= 0.5 || InpSellProb <= 0.0 ||
      InpBuyProb <= InpSellProb || InpSlAtr <= 0.0 || InpTpAtr <= 0.0)
      return INIT_PARAMETERS_INCORRECT;

   bool loaded = InpUseEmbedded ? model.LoadFromBuffer(gOnnxModelBytesN03) : model.Load(InpModelFile);
   if(!loaded) return INIT_FAILED;
   long ishape[3] = { 1, SEQ_LEN, N_CHANNELS };
   long oshape[2] = { 1, ONNX_N_OUTPUTS };
   if(!model.SetInputShape(0, ishape) || !model.SetOutputShape(0, oshape))
      return INIT_FAILED;

   if(InpUseH4Gate)
   {
      hEma200H4 = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
      if(hEma200H4 == INVALID_HANDLE)
      {
         Print("EA2027-N03: failed to create H4 EMA200 handle");
         return INIT_FAILED;
      }
   }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("EA2027-N03 OnnxSequenceCNN (slot 3) ready: buy>", InpBuyProb,
         " sell<", InpSellProb, " h4Gate=", InpUseH4Gate);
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

   float seq[], prob[];
   ArrayResize(seq, SEQ_INPUTS);
   ArrayResize(prob, ONNX_N_OUTPUTS);
   if(!BuildSequence(seq)) return;
   if(!model.Predict(seq, prob)) return;

   int trend = H4Trend();
   if(trend == 0) return;

   double lot = (InpRiskPct > 0.0)
      ? EA_LotFromRisk(_Symbol, InpRiskPct, g_atr * InpSlAtr)
      : InpFixedLot;
   if(lot <= 0.0) return;

   double slPts = g_atr * InpSlAtr;
   double tpPts = g_atr * InpTpAtr;
   double price, sl, tp;

   if(prob[0] > InpBuyProb && trend > 0 && InpAllowLong)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      sl = price - slPts * _Point;
      tp = price + tpPts * _Point;
      trade.Buy(lot, _Symbol, price, sl, tp, "N03 CNN up");
   }
   else if(prob[0] < InpSellProb && trend < 0 && InpAllowShort)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      sl = price + slPts * _Point;
      tp = price - tpPts * _Point;
      trade.Sell(lot, _Symbol, price, sl, tp, "N03 CNN down");
   }
}
