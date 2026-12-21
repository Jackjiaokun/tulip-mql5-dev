//+------------------------------------------------------------------+
//| EA2027-N15 OnnxHopfield (slot 15 / Modern Hopfield memory)         |
//| Serial: EA2027-N15 | Version: 1.00                                |
//| NEW TECH: Modern Hopfield associative memory (Ramsauer 2020) -     |
//| 16 learned patterns read per bar via softmax dot-product retrieval;|
//| 12 features -> [p_up, vol_hat]. ONNX-safe MatMul/Softmax/LayerNorm.|
//| STABILITY-FIRST ENGINE (new vs N10-N14):                           |
//|   1) confidence-scaled sizing (edge from 0.5 scales lot)           |
//|   2) equity drawdown brake (peak-to-trough choke on new risk)      |
//|   3) consecutive-loss cooldown (pause after a losing streak)       |
//| Volatility target sizing + staged trailing retained for return.    |
//| target ~700% at 1:2000 leverage, lower DD than N14. ENV demo only. |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>
#include <EA2027/OnnxModel.mqh>
#include <EA2027/OnnxModelDataN15.mqh>

input group "ONNX Model (slot 15 - Modern Hopfield)"
input bool   InpUseEmbedded = true;
input string InpModelFile = "EA2027_N15.onnx";
input double InpBuyProb  = 0.505;
input double InpSellProb = 0.495;

input group "Volatility-targeted sizing"
input bool   InpUseVolSizing = true;
input double InpVolRef     = 4.2;        // OPT: reference vol_hat (return lever)
input double InpVolLotMin  = 0.4;
input double InpVolLotMax  = 10.0;

input group "Stability: confidence-scaled sizing"
input bool   InpUseConfSizing = true;
input double InpConfNeutral   = 0.5;     // neutral probability
input double InpConfFull      = 0.25;    // |p-0.5| at which confidence multiplier = 1
input double InpConfMinMult   = 0.35;    // lot multiplier near neutral signal

input group "Stability: equity drawdown brake"
input bool   InpUseDDChoke    = true;
input double InpDDChokeStartPct = 8.0;   // start choking risk above this DD%
input double InpDDChokeFullPct  = 22.0;  // minimum multiplier at this DD%
input double InpDDChokeMinMult  = 0.25;  // deepest choke multiplier

input group "Stability: consecutive-loss cooldown"
input bool   InpUseLossCooldown = true;
input int    InpMaxConsecLoss   = 4;     // pause after N consecutive losses
input int    InpCooldownBars    = 6;     // bars to pause after a losing streak

input group "Staged trailing (profit engine, same as N14)"
input bool   InpUseTrailing  = true;
input double InpTrailStartAtr = 0.15;
input double InpTrailFarAtr   = 1.0;
input double InpTrailMidAtr   = 0.6;
input double InpTrailNearAtr  = 0.35;
input double InpStage2Atr     = 1.2;
input double InpStage3Atr     = 2.5;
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
input double InpTpAtr   = 10.0;
input int    InpMaxSpreadPoints = 0;

input group "Management"
input ulong  InpMagic = 20271264;
input int    InpDeviation = 30;

#define N_FEATURES    12
#define ONNX_N_OUTPUTS 2
#define FEAT_LOOKBACK  360

CTrade trade;
COnnxModel model;
datetime lastBar = 0;
double g_atr = 0.0;
int hEma200H4 = INVALID_HANDLE;
double g_equityPeak = 0.0;   // for drawdown brake
int g_cooldownLeft = 0;      // bars remaining in loss cooldown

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

// stability: count consecutive losing closed deals for this magic (most recent first)
int ConsecutiveLosses()
{
   if(!InpUseLossCooldown) return 0;
   int cnt = 0;
   int total = HistoryDealsTotal();
   for(int i = total - 1; i >= 0 && cnt < InpMaxConsecLoss; i--)
   {
      ulong ticket = HistoryDealGetTicket(i);
      if(ticket == 0) continue;
      if(HistoryDealGetInteger(ticket, DEAL_MAGIC) != (long)InpMagic) continue;
      long entry = HistoryDealGetInteger(ticket, DEAL_ENTRY);
      if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT) continue;
      double profit = HistoryDealGetDouble(ticket, DEAL_PROFIT)
                    + HistoryDealGetDouble(ticket, DEAL_SWAP)
                    + HistoryDealGetDouble(ticket, DEAL_COMMISSION);
      if(profit < 0.0) cnt++;
      else break;
   }
   return cnt;
}

// stability: equity drawdown brake multiplier in [min, 1]
double DrawdownBrake()
{
   if(!InpUseDDChoke) return 1.0;
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(eq > g_equityPeak) g_equityPeak = eq;
   if(g_equityPeak <= 0.0) return 1.0;
   double ddPct = (g_equityPeak - eq) / g_equityPeak * 100.0;
   if(ddPct <= InpDDChokeStartPct) return 1.0;
   double span = InpDDChokeFullPct - InpDDChokeStartPct;
   if(span <= 0.0) return InpDDChokeMinMult;
   double t = (ddPct - InpDDChokeStartPct) / span;
   if(t > 1.0) t = 1.0;
   return 1.0 - (1.0 - InpDDChokeMinMult) * t;
}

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
      if(!ok) Print("N15 trail modify failed ticket=", pos.Ticket(), " err=", GetLastError());
   }
}

int OnInit()
{
   if(!IsAllowedSymbol()) { Print("EA2027-N15: symbol '", _Symbol, "' not allowed"); return INIT_FAILED; }
   if(InpBuyProb <= 0.5 || InpBuyProb >= 1.0 || InpSellProb >= 0.5 || InpSellProb <= 0.0 ||
      InpBuyProb <= InpSellProb || InpVolRef <= 0.0 || InpSlAtr <= 0.0 || InpTpAtr <= 0.0)
      return INIT_PARAMETERS_INCORRECT;

   bool loaded = InpUseEmbedded ? model.LoadFromBuffer(gOnnxModelBytesN15) : model.Load(InpModelFile);
   if(!loaded) return INIT_FAILED;
   long ishape[2] = { 1, N_FEATURES };
   long oshape[2] = { 1, ONNX_N_OUTPUTS };
   if(!model.SetInputShape(0, ishape) || !model.SetOutputShape(0, oshape)) return INIT_FAILED;

   if(InpUseH4Gate)
   {
      hEma200H4 = iMA(_Symbol, PERIOD_H4, 200, 0, MODE_EMA, PRICE_CLOSE);
      if(hEma200H4 == INVALID_HANDLE) return INIT_FAILED;
   }

   g_equityPeak = AccountInfoDouble(ACCOUNT_EQUITY);
   if(g_equityPeak <= 0.0) g_equityPeak = 10000.0;
   g_cooldownLeft = 0;
   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("EA2027-N15 OnnxHopfield (slot 15) ready: buy>", InpBuyProb, " sell<", InpSellProb,
         " volRef=", InpVolRef, " confSizing=", InpUseConfSizing,
         " ddChoke=", InpUseDDChoke, " lossCooldown=", InpUseLossCooldown,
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
   // stability: update equity peak every tick so brake tracks intrabar equity
   double eq = AccountInfoDouble(ACCOUNT_EQUITY);
   if(InpUseDDChoke && eq > g_equityPeak) g_equityPeak = eq;

   if(!EA_IsNewBar(_Symbol, InpSignalTF, lastBar)) return;
   if(InpMaxSpreadPoints > 0 && EA_SpreadPoints(_Symbol) > InpMaxSpreadPoints) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;

   // stability: decrement cooldown, then check losing streak
   if(g_cooldownLeft > 0) { g_cooldownLeft--; return; }
   if(InpUseLossCooldown && ConsecutiveLosses() >= InpMaxConsecLoss)
   {
      g_cooldownLeft = InpCooldownBars;
      return;
   }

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
   // stability 1: confidence-scaled sizing
   double confMult = 1.0;
   if(InpUseConfSizing)
   {
      double edge = MathAbs(pUp - InpConfNeutral);
      double c = InpConfMinMult + (1.0 - InpConfMinMult) * MathMin(edge / InpConfFull, 1.0);
      if(c < InpConfMinMult) c = InpConfMinMult;
      if(c > 1.0) c = 1.0;
      confMult = c;
   }
   // stability 2: equity drawdown brake
   double ddMult = DrawdownBrake();

   double risk = InpRiskPct * volMult * confMult * ddMult;
   double lot = (risk > 0.0) ? EA_LotFromRisk(_Symbol, risk, g_atr * InpSlAtr) : InpFixedLot * volMult;
   if(lot <= 0.0) return;

   double slPts = g_atr * InpSlAtr;
   double tpPts = g_atr * InpTpAtr;
   double price, sl, tp;
   if(wantLong)
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      sl = price - slPts * _Point; tp = price + tpPts * _Point;
      trade.Buy(lot, _Symbol, price, sl, tp, "N15 Hopfield up");
   }
   else
   {
      price = SymbolInfoDouble(_Symbol, SYMBOL_BID);
      sl = price + slPts * _Point; tp = price - tpPts * _Point;
      trade.Sell(lot, _Symbol, price, sl, tp, "N15 Hopfield down");
   }
}
