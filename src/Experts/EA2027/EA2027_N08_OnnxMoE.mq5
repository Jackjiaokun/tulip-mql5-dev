//+------------------------------------------------------------------+
//| EA2027-N08 OnnxMoE (ONNX slot 8 / mixture-of-experts)              |
//| Serial: EA2027-N08 | Version: 1.00                                |
//| NEW: 4-expert ONNX MoE with softmax gating. Model outputs         |
//| [fused, e0, e1, e2, e3]; EA computes std(e0..e3) as epistemic      |
//| uncertainty and SKIPS trades when experts disagree (uncertain).   |
//| Entry: fused prob extreme + low disagreement + H4 trend gate.     |
//| Exit: staged breakeven engine (the proven N07 high-win-rate core).|
//| 12 features reproduced bit-for-bit from onnx_train_n08.py.        |
//| This is an ENVIRONMENT demo (slot 8), not a production signal.    |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>
#include <EA2027/OnnxModel.mqh>
#include <EA2027/OnnxModelDataN08.mqh>

input group "ONNX Model (slot 8 - MoE)"
input bool   InpUseEmbedded = true;
input string InpModelFile = "EA2027_N08.onnx";
input double InpBuyProb    = 0.58;       // OPT: min fused P(up) for long
input double InpSellProb   = 0.42;       // OPT: max fused P(up) for short
input double InpMaxDisagree = 0.15;      // OPT: skip if std(e0..e3) above this

input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Signal"
input ENUM_TIMEFRAMES InpSignalTF = PERIOD_H1;
input bool   InpUseH4Gate = true;
input bool   InpAllowLong  = true;
input bool   InpAllowShort = true;

input group "Breakeven engine (win-rate core)"
input bool   InpUseBreakeven    = true;
input double InpBreakevenAtr    = 0.10;   // OPT: profit trigger in ATR
input double InpBreakevenLock   = 50;     // OPT: lock points above/below entry

input group "Risk"
input double InpSlAtr   = 2.0;            // OPT: initial stop in ATR
input double InpTpAtr   = 3.0;            // OPT: take profit in ATR
input double InpRiskPct = 1.0;
input double InpFixedLot = 0.20;
input int    InpMaxSpreadPoints = 0;

input group "Management"
input ulong  InpMagic = 20271257;
input int    InpDeviation = 30;

#define N_FEATURES    12
#define ONNX_N_OUTPUTS 5
#define FEAT_LOOKBACK  360

CTrade trade;
COnnxModel model;
datetime lastBar = 0;
double g_atr = 0.0;
int hEma200H4 = INVALID_HANDLE;
int hAtr = INVALID_HANDLE;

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
   for(int i = 1; i < n; i++) out[i] = a * x[i] + (1.0 - a) * out[i - 1];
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
   for(int i = 1; i < n; i++) out[i] = out[i - 1] + a * (x[i] - out[i - 1]);
}
void RsiSeries(const double &c[], double &out[], const int period)
{
   int n = ArraySize(c);
   double diff[]; ArrayResize(diff, n);
   diff[0] = 0.0;
   for(int i = 1; i < n; i++) diff[i] = c[i] - c[i - 1];
   double gain[], loss[]; ArrayResize(gain, n); ArrayResize(loss, n);
   for(int i = 0; i < n; i++) { gain[i] = MathMax(diff[i], 0.0); loss[i] = MathMax(-diff[i], 0.0); }
   Wilder(gain, gain, period); Wilder(loss, loss, period);
   ArrayResize(out, n);
   for(int i = 0; i < n; i++)
   {
      double denom = gain[i] + loss[i];
      if(denom < 1e-12) { out[i] = 50.0; continue; }
      double rs = (loss[i] > 1e-12) ? gain[i] / loss[i] : 1.0;
      out[i] = 100.0 - 100.0 / (1.0 + rs);
   }
}
double Lag(const double &arr[], const int m, const int k) { return arr[m - k]; }

bool BuildFeatures(float &feats[])
{
   double h[], l[], c[];
   ArraySetAsSeries(h, false); ArraySetAsSeries(l, false); ArraySetAsSeries(c, false);
   if(CopyHigh(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, h)  != FEAT_LOOKBACK) return false;
   if(CopyLow(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, l)   != FEAT_LOOKBACK) return false;
   if(CopyClose(_Symbol, InpSignalTF, 1, FEAT_LOOKBACK, c) != FEAT_LOOKBACK) return false;

   double tr[], atr14[], atr50[], e20[], e50[], r14[];
   TrueRange(h, l, c, tr);
   Wilder(tr, atr14, 14); Wilder(tr, atr50, 50);
   EmaSeries(c, e20, 20); EmaSeries(c, e50, 50);
   RsiSeries(c, r14, 14);

   int m = FEAT_LOOKBACK - 1;
   double a = MathMax(atr14[m], 1e-9);
   double hh20 = 0.0, ll20 = DBL_MAX, hh50 = 0.0, ll50 = DBL_MAX;
   for(int i = m - 19; i <= m; i++) { hh20 = MathMax(hh20, h[i]); ll20 = MathMin(ll20, l[i]); }
   for(int i = m - 49; i <= m; i++) { hh50 = MathMax(hh50, h[i]); ll50 = MathMin(ll50, l[i]); }

   feats[0]  = (float)((c[m] - Lag(c, m, 1))  / a);
   feats[1]  = (float)((c[m] - Lag(c, m, 5))  / a);
   feats[2]  = (float)((c[m] - Lag(c, m, 20)) / a);
   feats[3]  = (float)((r14[m] - 50.0) / 50.0);
   feats[4]  = (float)((c[m] - e20[m]) / a);
   feats[5]  = (float)((c[m] - e50[m]) / a);
   feats[6]  = (float)((e20[m] - e50[m]) / a);
   feats[7]  = (float)((e20[m] - Lag(e20, m, 5)) / a);
   feats[8]  = (float)(atr14[m] / c[m] * 1000.0);
   feats[9]  = (float)(2.0 * (c[m] - ll20) / MathMax(hh20 - ll20, 1e-9) - 1.0);
   feats[10] = (float)(atr14[m] / MathMax(atr50[m], 1e-9) - 1.0);
   feats[11] = (float)(2.0 * (c[m] - ll50) / MathMax(hh50 - ll50, 1e-9) - 1.0);
   g_atr = atr14[m] / _Point;
   return true;
}

double AtrPoints()
{
   double v[1];
   if(CopyBuffer(hAtr, 0, 1, 1, v) != 1) return 0.0;
   return v[0] / _Point;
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

// std of the 4 expert probabilities = epistemic uncertainty (disagreement)
double ExpertDisagreement(const float &out[])
{
   double s = 0.0, s2 = 0.0;
   for(int i = 1; i < ONNX_N_OUTPUTS; i++) { s += out[i]; s2 += out[i] * out[i]; }
   int k = ONNX_N_OUTPUTS - 1;
   double mean = s / k;
   double var = s2 / k - mean * mean;
   if(var < 0.0) var = 0.0;
   return MathSqrt(var);
}

// Staged breakeven engine - the high-win-rate core (G18/N07 style).
void ManagePositions()
{
   double atrPts = AtrPoints();
   if(atrPts <= 0.0) return;
   double beTrigger = atrPts * InpBreakevenAtr;
   CPositionInfo pos;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;
      double sl = pos.StopLoss();
      double entry = pos.PriceOpen();
      double newSL = sl;
      if(pos.Type() == POSITION_TYPE_BUY)
      {
         double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
         double profitPts = (bid - entry) / _Point;
         if(InpUseBreakeven && profitPts >= beTrigger)
         {
            double beSL = entry + InpBreakevenLock * _Point;
            if(beSL > newSL) newSL = beSL;
         }
         if(newSL <= sl) continue;
      }
      else if(pos.Type() == POSITION_TYPE_SELL)
      {
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         double profitPts = (entry - ask) / _Point;
         if(InpUseBreakeven && profitPts >= beTrigger)
         {
            double beSL = entry - InpBreakevenLock * _Point;
            if(newSL == 0.0 || beSL < newSL) newSL = beSL;
         }
         if(newSL != 0.0 && newSL >= sl && sl != 0.0) continue;
      }
      else continue;
      bool ok = trade.PositionModify(pos.Ticket(), newSL, 0.0);
      if(!ok) Print("N08 BE modify failed ticket=", pos.Ticket(), " err=", GetLastError());
   }
}

int OnInit()
{
   if(!IsAllowedSymbol()) { Print("EA2027-N08: symbol '", _Symbol, "' not allowed"); return INIT_FAILED; }
   if(InpBuyProb <= 0.5 || InpBuyProb >= 1.0 || InpSellProb >= 0.5 || InpSellProb <= 0.0 ||
      InpBuyProb <= InpSellProb || InpSlAtr <= 0.0 || InpTpAtr <= 0.0 ||
      InpBreakevenAtr <= 0.0 || InpMaxDisagree < 0.0 || InpMaxDisagree > 0.5)
      return INIT_PARAMETERS_INCORRECT;

   bool loaded = InpUseEmbedded ? model.LoadFromBuffer(gOnnxModelBytesN08) : model.Load(InpModelFile);
   if(!loaded) return INIT_FAILED;
   long ishape[2] = { 1, N_FEATURES };
   long oshape[2] = { 1, ONNX_N_OUTPUTS };
   if(!model.SetInputShape(0, ishape) || !model.SetOutputShape(0, oshape)) return INIT_FAILED;

   hAtr = iATR(_Symbol, InpSignalTF, 14);
   if(hAtr == INVALID_HANDLE) return INIT_FAILED;
   if(InpUseH4Gate)
   {
      hEma200H4 = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
      if(hEma200H4 == INVALID_HANDLE) return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("EA2027-N08 OnnxMoE (slot 8) ready: buy>", InpBuyProb, " sell<", InpSellProb,
         " maxDisagree=", InpMaxDisagree, " be=", InpBreakevenAtr, "/", InpBreakevenLock,
         " h4Gate=", InpUseH4Gate);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   model.Release();
   if(hAtr != INVALID_HANDLE) IndicatorRelease(hAtr);
   if(hEma200H4 != INVALID_HANDLE) IndicatorRelease(hEma200H4);
}

void OnTick()
{
   ManagePositions();
   if(!EA_IsNewBar(_Symbol, InpSignalTF, lastBar)) return;
   if(InpMaxSpreadPoints > 0 && EA_SpreadPoints(_Symbol) > InpMaxSpreadPoints) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;

   float feats[], moe[];
   ArrayResize(feats, N_FEATURES); ArrayResize(moe, ONNX_N_OUTPUTS);
   if(!BuildFeatures(feats)) return;
   if(!model.Predict(feats, moe)) return;

   // Uncertainty gate: if experts disagree, the regime is ambiguous -> skip.
   double disagree = ExpertDisagreement(moe);
   if(disagree > InpMaxDisagree) return;

   int trend = H4Trend();
   if(trend == 0) return;

   double lot = (InpRiskPct > 0.0)
      ? EA_LotFromRisk(_Symbol, InpRiskPct, g_atr * InpSlAtr)
      : InpFixedLot;
   if(lot <= 0.0) return;

   double slPts = g_atr * InpSlAtr;
   double tpPts = g_atr * InpTpAtr;
   double price, sl, tp;
   if(moe[0] > InpBuyProb && trend > 0 && InpAllowLong)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      sl = price - slPts * _Point; tp = price + tpPts * _Point;
      trade.Buy(lot, _Symbol, price, sl, tp, "N08 MoE up");
   }
   else if(moe[0] < InpSellProb && trend < 0 && InpAllowShort)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      sl = price + slPts * _Point; tp = price - tpPts * _Point;
      trade.Sell(lot, _Symbol, price, sl, tp, "N08 MoE down");
   }
}
