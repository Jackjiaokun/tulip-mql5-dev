//+------------------------------------------------------------------+
//| EA2027-N13 OnnxKAN (ONNX slot 13 / Fourier KAN)                    |
//| Serial: EA2027-N13 | Version: 1.00                                |
//| NEW TECH: Fourier KAN (Kolmogorov-Arnold Network). Unlike slots   |
//| 1-12 with FIXED activations + learnable weights, KAN learns the   |
//| ACTIVATION itself: each edge is a Fourier series (cos/sin harmonics|
//| k=1..4). Graph uses only Cos/Sin/MatMul/Add -> MQL5 safe.          |
//| 12 features (bit-for-bit from onnx_train_n13.py) -> [p_up,vol_hat].|
//| Volatility-targeted sizing + staged trailing profit engine ->     |
//| target ~500% return. ENVIRONMENT demo, not production.            |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>
#include <EA2027/OnnxModel.mqh>
#include <EA2027/OnnxModelDataN13.mqh>

input group "ONNX Model (slot 13 - Fourier KAN)"
input bool   InpUseEmbedded = true;
input string InpModelFile = "EA2027_N13.onnx";
input double InpBuyProb  = 0.55;
input double InpSellProb = 0.45;

input group "Volatility-targeted sizing"
input bool   InpUseVolSizing = true;
input double InpVolRef     = 2.3;        // OPT: reference vol_hat (main return lever)
input double InpVolLotMin  = 0.4;
input double InpVolLotMax  = 3.0;

input group "Staged trailing (new exit engine)"
input bool   InpUseTrailing  = true;
input double InpTrailStartAtr = 0.15;    // OPT: profit ATR before trailing
input double InpTrailFarAtr   = 1.0;     // OPT: trailing dist at low profit
input double InpTrailMidAtr   = 0.6;     // OPT: trailing dist at mid profit
input double InpTrailNearAtr  = 0.35;    // OPT: trailing dist at high profit
input double InpStage2Atr     = 1.2;     // profit ATR to switch to mid
input double InpStage3Atr     = 2.5;     // profit ATR to switch to near
input int    InpTrailStepPts  = 10;

input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Signal"
input ENUM_TIMEFRAMES InpSignalTF = PERIOD_H1;
input bool   InpUseH4Gate = true;
input bool   InpAllowLong  = true;
input bool   InpAllowShort = true;

input group "Risk"
input double InpRiskPct = 1.0;
input double InpFixedLot = 0.20;
input double InpSlAtr   = 2.0;
input double InpTpAtr   = 10.0;          // wide: staged trailing exits instead
input int    InpMaxSpreadPoints = 0;

input group "Management"
input ulong  InpMagic = 20271262;
input int    InpDeviation = 30;

#define N_FEATURES    12
#define ONNX_N_OUTPUTS 2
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

// Staged trailing: distance tightens as profit grows -> lock trend profit.
void ManagePositions()
{
   double atrPts = g_atr;
   if(atrPts <= 0.0) return;
   double startPts = atrPts * InpTrailStartAtr;
   double farPts  = atrPts * InpTrailFarAtr;
   double midPts  = atrPts * InpTrailMidAtr;
   double nearPts = atrPts * InpTrailNearAtr;
   double s2 = atrPts * InpStage2Atr;
   double s3 = atrPts * InpStage3Atr;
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
         double profitPts = bid - entry;
         if(InpUseTrailing && profitPts >= startPts)
         {
            double dist = farPts;
            if(profitPts >= s2) dist = midPts;
            if(profitPts >= s3) dist = nearPts;
            double tSL = bid - dist;
            if(tSL > newSL + InpTrailStepPts * _Point) newSL = tSL;
         }
         if(newSL <= sl) continue;
      }
      else if(pos.Type() == POSITION_TYPE_SELL)
      {
         double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
         double profitPts = entry - ask;
         if(InpUseTrailing && profitPts >= startPts)
         {
            double dist = farPts;
            if(profitPts >= s2) dist = midPts;
            if(profitPts >= s3) dist = nearPts;
            double tSL = ask + dist;
            if(newSL == 0.0 || tSL < newSL - InpTrailStepPts * _Point) newSL = tSL;
         }
         if(newSL != 0.0 && newSL >= sl && sl != 0.0) continue;
      }
      else continue;
      bool ok = trade.PositionModify(pos.Ticket(), newSL, 0.0);
      if(!ok) Print("N13 trail modify failed ticket=", pos.Ticket(), " err=", GetLastError());
   }
}

int OnInit()
{
   if(!IsAllowedSymbol()) { Print("EA2027-N13: symbol '", _Symbol, "' not allowed"); return INIT_FAILED; }
   if(InpBuyProb <= 0.5 || InpBuyProb >= 1.0 || InpSellProb >= 0.5 || InpSellProb <= 0.0 ||
      InpBuyProb <= InpSellProb || InpVolRef <= 0.0 || InpSlAtr <= 0.0 || InpTpAtr <= 0.0)
      return INIT_PARAMETERS_INCORRECT;

   bool loaded = InpUseEmbedded ? model.LoadFromBuffer(gOnnxModelBytesN13) : model.Load(InpModelFile);
   if(!loaded) return INIT_FAILED;
   long ishape[2] = { 1, N_FEATURES };
   long oshape[2] = { 1, ONNX_N_OUTPUTS };
   if(!model.SetInputShape(0, ishape) || !model.SetOutputShape(0, oshape)) return INIT_FAILED;

   if(InpUseH4Gate)
   {
      hEma200H4 = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
      if(hEma200H4 == INVALID_HANDLE) return INIT_FAILED;
   }

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("EA2027-N13 OnnxKAN (slot 13) ready: buy>", InpBuyProb, " sell<", InpSellProb,
         " volRef=", InpVolRef, " stagedTrail=", InpTrailFarAtr, "/", InpTrailMidAtr, "/", InpTrailNearAtr,
         " h4Gate=", InpUseH4Gate);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   model.Release();
   if(hEma200H4 != INVALID_HANDLE) IndicatorRelease(hEma200H4);
}

void OnTick()
{
   ManagePositions();
   if(!EA_IsNewBar(_Symbol, InpSignalTF, lastBar)) return;
   if(InpMaxSpreadPoints > 0 && EA_SpreadPoints(_Symbol) > InpMaxSpreadPoints) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;

   float feats[], out[];
   ArrayResize(feats, N_FEATURES); ArrayResize(out, ONNX_N_OUTPUTS);
   if(!BuildFeatures(feats)) return;
   if(!model.Predict(feats, out)) return;

   double pUp = out[0];
   double volHat = out[1];

   int trend = H4Trend();
   if(trend == 0) return;
   bool wantLong  = (pUp > InpBuyProb && trend > 0 && InpAllowLong);
   bool wantShort = (pUp < InpSellProb && trend < 0 && InpAllowShort);
   if(!wantLong && !wantShort) return;

   double volMult = 1.0;
   if(InpUseVolSizing)
   {
      volMult = InpVolRef / MathMax(volHat, 1e-3);
      if(volMult < InpVolLotMin) volMult = InpVolLotMin;
      if(volMult > InpVolLotMax) volMult = InpVolLotMax;
   }
   double risk = InpRiskPct * volMult;
   double lot = (risk > 0.0) ? EA_LotFromRisk(_Symbol, risk, g_atr * InpSlAtr) : InpFixedLot * volMult;
   if(lot <= 0.0) return;

   double slPts = g_atr * InpSlAtr;
   double tpPts = g_atr * InpTpAtr;
   double price, sl, tp;
   if(wantLong)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      sl = price - slPts * _Point; tp = price + tpPts * _Point;
      trade.Buy(lot, _Symbol, price, sl, tp, "N13 KAN up");
   }
   else
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      sl = price + slPts * _Point; tp = price - tpPts * _Point;
      trade.Sell(lot, _Symbol, price, sl, tp, "N13 KAN down");
   }
}
