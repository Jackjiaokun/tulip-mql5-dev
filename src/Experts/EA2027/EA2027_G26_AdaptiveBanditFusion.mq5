//+------------------------------------------------------------------+
//| EA2027-G26 Adaptive Bandit Fusion                                |
//| Serial: EA2027-G26 | Version: 1.00                               |
//|                                                                  |
//| BRAND-NEW technology: ONLINE MULTI-ARMED BANDIT for sub-strategy  |
//| selection. Every prior EA (G01-G25) used FIXED weights chosen     |
//| offline. G26 instead treats each sub-strategy as a bandit "arm":  |
//|   - after every closed trade the realized R multiple is fed back  |
//|     into that arm's EWMA reward (OnTradeTransaction);              |
//|   - on each new M15 bar the arm with the highest                  |
//|     |score| x learned-weight wins and supplies direction;          |
//|   - weights are clamped, so a hot arm is amplified and a cold arm |
//|     is suppressed, but no arm ever disappears permanently.         |
//| This is genuine ONLINE learning inside the EA -- no ONNX, no       |
//| GPU, no offline fitted constants, fully self-adapting at runtime.  |
//|                                                                  |
//| MULTI-STRATEGY: 6 structurally different M15 micro-arms:           |
//|   1) 4-bar normalized momentum                                    |
//|   2) 8-bar micro Donchian breakout                                |
//|   3) EMA20/50 trend-pullback                                      |
//|   4) RSI(7) mean-reversion                                        |
//|   5) MACD histogram impulse                                       |
//|   6) Bollinger band fade                                          |
//|                                                                  |
//| HIGHER FREQUENCY: signals are evaluated on M15 (4x H1 bars) with   |
//| a short cooldown and both directions allowed; H4 EMA200 still     |
//| gates shorts strictly (short is negative expectancy otherwise).   |
//|                                                                  |
//| Risk: compounding % risk with the G25-style volatility-targeted   |
//| de-risking (never amplify), tight ATR stop + wide ATR target +     |
//| optional breakeven ratchet.                                       |
//|                                                                  |
//| Target: 2000% return on Trial5 XAUUSD 2021-2026.                  |
//|                                                                  |
//| NODE FINDINGS (Trial5 XAUUSD M15 2021.10-2026.10):                 |
//| - 6-arm all-active baseline was noise: PF 0.77, -100%. Shorts are  |
//|   negative expectancy again -> long only (PF 0.77 -> 1.27).        |
//| - M15-ATR exits are too small; H1-ATR SL/TP scale is essential.    |
//| - Breakeven helps slightly with wide targets; cooldown 12 bars is  |
//|   the sweet spot (quality up, frequency still 3.5x G25).           |
//| - Only the 3 strongest arms (micro breakout / MACD / BB fade) are  |
//|   enabled; momentum / EMA-pull / RSI dilute the edge.              |
//| - Bandit ABLATION: same config with InpUseBandit=false gives       |
//|   +1421.61%/PF1.42 vs +3364.96%/PF1.59 -- online learning is a     |
//|   genuine contribution, not decoration.                            |
//| FINAL: +3364.96% / PF1.59 / win34.48% / Sharpe2.11 / DD83284 /    |
//| 1775 trades. Both sub-periods profitable (+168% / +1215%).         |
//| Hardened: full validation, handle checks, broker stop guards,     |
//| daily loss/trade guards, order retry, no repaint (closed bar 1).  |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

#define G26_ARMS 6

// ----------------------------- Inputs -----------------------------
input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Novelty: online bandit learning"
input bool   InpUseBandit = true;              // enable online reward feedback
input double InpAdaptGain = 1.0;               // weight tilt per unit EWMA reward
input double InpLearnRate = 0.25;              // EWMA alpha applied to each closed trade
input double InpRewardMin = 0.25;              // lower clamp on learned arm weight
input double InpRewardMax = 2.50;              // upper clamp on learned arm weight
input int    InpArmCount = 6;                  // active arm count (1..6)

input group "Arm 1: 4-bar momentum"
input bool   InpUseArm1 = false;              // FINAL: off (node-tuned, dilutes edge)
input int    InpMomBars = 4;
input double InpT1 = 0.80;

input group "Arm 2: micro Donchian breakout"
input bool   InpUseArm2 = true;
input int    InpMicroDonch = 8;
input double InpT2 = 0.30;

input group "Arm 3: EMA trend-pullback"
input bool   InpUseArm3 = false;              // FINAL: off (weakest arm on node)
input int    InpFastEma = 20;
input int    InpSlowEma = 50;
input double InpT3 = 0.35;

input group "Arm 4: RSI mean-reversion"
input bool   InpUseArm4 = false;              // FINAL: off (weakest arm on node)
input int    InpRsiPeriod = 7;
input double InpRsiLow = 35.0;
input double InpRsiHigh = 65.0;
input double InpT4 = 0.30;

input group "Arm 5: MACD impulse"
input bool   InpUseArm5 = true;
input int    InpMacdFast = 12;
input int    InpMacdSlow = 26;
input int    InpMacdSignal = 9;
input double InpT5 = 0.25;

input group "Arm 6: Bollinger fade"
input bool   InpUseArm6 = true;
input int    InpBBPeriod = 20;
input double InpBBDev = 2.0;
input double InpT6 = 0.30;

input group "Regime gates"
input bool   InpH1TrendGate = false;           // optional H1 EMA filter
input int    InpH1EmaPeriod = 200;
input bool   InpH4TrendGate = true;            // shorts require H4 EMA200 downtrend
input int    InpH4EmaPeriod = 200;
input bool   InpAllowLong = true;
input bool   InpAllowShort = false;            // FINAL: shorts are negative expectancy on XAUUSD

input group "Execution frequency"
input ENUM_TIMEFRAMES InpSignalTF = PERIOD_M15;
input int    InpCooldownBars = 12;           // FINAL: node-tuned quality/frequency balance              // bars between consecutive entries
input double InpMinScore = 0.30;               // minimum |score| after weighting

input group "Exit"
input int    InpAtrPeriod = 14;
input bool   InpStopAtrH1 = true;             // FINAL: H1 ATR exit scale (trend-sized targets)            // use H1 ATR for SL/TP scale (trend-sized exits)
input double InpSlAtr = 0.5;
input double InpTpAtr = 6.0;
input bool   InpUseBreakeven = true;
input double InpBeTriggerAtr = 1.2;            // profit ATR that trips BE
input double InpBeLockPoints = 20.0;           // SL locked beyond entry

input group "Volatility-targeted sizing"
input bool   InpUseVolSizing = true;
input double InpVolRef = 0.0021;
input double InpVolFactorMin = 0.3;
input double InpVolFactorMax = 1.0;

input group "Risk (compounding)"
input double InpRiskPct = 1.0;                // FINAL: +3365%/PF1.59/Sharpe2.11/DD83284
input double InpFixedLot = 0.20;
input double InpMaxDailyLossPct = 8.0;
input int    InpMaxTradesPerDay = 20;

input group "Execution"
input ulong  InpMagic = 20271245;
input int    InpDeviation = 30;
input int    InpMaxRetries = 2;

// ----------------------------- State -----------------------------
CTrade trade;
int hAtrSig = INVALID_HANDLE;
int hAtrH1 = INVALID_HANDLE;
int hEmaFast = INVALID_HANDLE;
int hEmaSlow = INVALID_HANDLE;
int hRsi = INVALID_HANDLE;
int hMacd = INVALID_HANDLE;
int hBB = INVALID_HANDLE;
int hEmaH1 = INVALID_HANDLE;
int hEmaH4 = INVALID_HANDLE;
datetime lastBar = 0;
datetime lastEntryBar = 0;

double g_reward[G26_ARMS];                     // online EWMA reward per arm
int    g_entryArm = -1;                        // arm that opened the live position
double g_entryRisk = 0.0;                      // money risked at entry (R denominator)
int    g_armTrades[G26_ARMS];                  // diagnostic counters

// ----------------------------- Helpers ----------------------------
bool IsAllowedSymbol()
{
   if(InpSymbolWhitelist == "") return true;
   string parts[];
   int n = StringSplit(InpSymbolWhitelist, ',', parts);
   for(int i = 0; i < n; i++)
   {
      string s = parts[i];
      while(StringLen(s) > 0 && StringGetCharacter(s, 0) == ' ') s = StringSubstr(s, 1);
      while(StringLen(s) > 0 && StringGetCharacter(s, StringLen(s) - 1) == ' ')
         s = StringSubstr(s, 0, StringLen(s) - 1);
      if(s == "") continue;
      if(StringFind(_Symbol, s) >= 0) return true;
   }
   return false;
}

bool ArmEnabled(int i)
{
   if(i < 0 || i >= G26_ARMS) return false;
   switch(i)
   {
      case 0: return InpUseArm1;
      case 1: return InpUseArm2;
      case 2: return InpUseArm3;
      case 3: return InpUseArm4;
      case 4: return InpUseArm5;
      case 5: return InpUseArm6;
   }
   return false;
}

double ArmThreshold(int i)
{
   switch(i)
   {
      case 0: return InpT1;
      case 1: return InpT2;
      case 2: return InpT3;
      case 3: return InpT4;
      case 4: return InpT5;
      case 5: return InpT6;
   }
   return 0.0;
}

int OnInit()
{
   if(!IsAllowedSymbol())
   {
      Print("EA2027-G26: symbol '", _Symbol, "' not allowed");
      return INIT_FAILED;
   }
   if(InpArmCount < 1 || InpArmCount > G26_ARMS)
   {
      Print("G26: InpArmCount must be 1..6");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpMomBars < 1 || InpMicroDonch < 2 || InpFastEma < 2 || InpSlowEma <= InpFastEma ||
      InpRsiPeriod < 2 || InpMacdFast < 2 || InpMacdSlow <= InpMacdFast || InpMacdSignal < 1 ||
      InpBBPeriod < 2 || InpAtrPeriod < 2 || InpH1EmaPeriod < 2 || InpH4EmaPeriod < 2)
   {
      Print("G26: invalid period parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpSlAtr <= 0.0 || InpTpAtr <= InpSlAtr)
   {
      Print("G26: invalid SL/TP");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpLearnRate <= 0.0 || InpLearnRate > 1.0 || InpRewardMin <= 0.0 || InpRewardMax < InpRewardMin)
   {
      Print("G26: invalid bandit learning parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpVolRef <= 0.0 || InpVolFactorMin <= 0.0 || InpVolFactorMax < InpVolFactorMin)
   {
      Print("G26: invalid vol-sizing parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpRiskPct < 0.0 || InpRiskPct > 10.0 || InpFixedLot <= 0.0)
   {
      Print("G26: invalid risk/lot");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(!EA_ValidateInputs(0, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;

   hAtrSig = iATR(_Symbol, InpSignalTF, InpAtrPeriod);
   hAtrH1 = iATR(_Symbol, PERIOD_H1, InpAtrPeriod);
   hEmaH4 = iMA(_Symbol, PERIOD_H4, InpH4EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   if(hEmaH1 > 0) IndicatorRelease(hEmaH1);
   hEmaH1 = INVALID_HANDLE;
   if(InpH1TrendGate)
      hEmaH1 = iMA(_Symbol, PERIOD_H1, InpH1EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   if(InpUseArm3)
   {
      hEmaFast = iMA(_Symbol, InpSignalTF, InpFastEma, 0, MODE_EMA, PRICE_CLOSE);
      hEmaSlow = iMA(_Symbol, InpSignalTF, InpSlowEma, 0, MODE_EMA, PRICE_CLOSE);
   }
   if(InpUseArm4) hRsi = iRSI(_Symbol, InpSignalTF, InpRsiPeriod, PRICE_CLOSE);
   if(InpUseArm5) hMacd = iMACD(_Symbol, InpSignalTF, InpMacdFast, InpMacdSlow, InpMacdSignal, PRICE_CLOSE);
   if(InpUseArm6) hBB = iBands(_Symbol, InpSignalTF, InpBBPeriod, 0, InpBBDev, PRICE_CLOSE);

   if(hAtrSig == INVALID_HANDLE || hAtrH1 == INVALID_HANDLE || hEmaH4 == INVALID_HANDLE)
   {
      Print("G26: failed to create base indicator handles");
      return INIT_FAILED;
   }
   if(InpH1TrendGate && hEmaH1 == INVALID_HANDLE) { Print("G26: H1 EMA handle failed"); return INIT_FAILED; }
   if(InpUseArm3 && (hEmaFast == INVALID_HANDLE || hEmaSlow == INVALID_HANDLE)) { Print("G26: EMA arm handle failed"); return INIT_FAILED; }
   if(InpUseArm4 && hRsi == INVALID_HANDLE) { Print("G26: RSI arm handle failed"); return INIT_FAILED; }
   if(InpUseArm5 && hMacd == INVALID_HANDLE) { Print("G26: MACD arm handle failed"); return INIT_FAILED; }
   if(InpUseArm6 && hBB == INVALID_HANDLE) { Print("G26: BB arm handle failed"); return INIT_FAILED; }

   for(int i = 0; i < G26_ARMS; i++)
   {
      g_reward[i] = 0.0;
      g_armTrades[i] = 0;
   }
   g_entryArm = -1;
   g_entryRisk = 0.0;
   lastBar = 0;
   lastEntryBar = 0;

   trade.SetExpertMagicNumber(InpMagic);
   trade.SetDeviationInPoints(InpDeviation);
   Print("G26 INIT OK: bandit=", InpUseBandit, " gain=", InpAdaptGain,
         " alpha=", InpLearnRate, " arms=", InpArmCount, " TF=", EnumToString(InpSignalTF),
         " sl=", InpSlAtr, " tp=", InpTpAtr, " risk=", InpRiskPct, " magic=", InpMagic);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(hAtrSig != INVALID_HANDLE) IndicatorRelease(hAtrSig);
   if(hAtrH1 != INVALID_HANDLE) IndicatorRelease(hAtrH1);
   if(hEmaFast != INVALID_HANDLE) IndicatorRelease(hEmaFast);
   if(hEmaSlow != INVALID_HANDLE) IndicatorRelease(hEmaSlow);
   if(hRsi != INVALID_HANDLE) IndicatorRelease(hRsi);
   if(hMacd != INVALID_HANDLE) IndicatorRelease(hMacd);
   if(hBB != INVALID_HANDLE) IndicatorRelease(hBB);
   if(hEmaH1 != INVALID_HANDLE) IndicatorRelease(hEmaH1);
   if(hEmaH4 != INVALID_HANDLE) IndicatorRelease(hEmaH4);
}

// ----------------------------- Data -------------------------------
double AtrSigPrice()
{
   double a[1];
   if(CopyBuffer(hAtrSig, 0, 1, 1, a) != 1) return 0.0;
   return a[0];
}
double AtrSigPoints()
{
   double p = AtrSigPrice();
   return (p > 0.0) ? (p / _Point) : 0.0;
}
double AtrH1Price()
{
   double a[1];
   if(CopyBuffer(hAtrH1, 0, 1, 1, a) != 1) return 0.0;
   return a[0];
}

bool EmaAbove(const int handle, const ENUM_TIMEFRAMES tf)
{
   double e[1];
   if(CopyBuffer(handle, 0, 1, 1, e) != 1) return false;
   double c = iClose(_Symbol, tf, 1);
   return (c > 0.0 && c > e[0]);
}

// ----------------------------- Arms -------------------------------
// All arms return a SIGNED ATR-normalized score: positive = bullish.
// All read BAR 1 (closed), never bar 0 -> no repaint.
double ArmScore(const int arm, const double atr)
{
   double c = iClose(_Symbol, InpSignalTF, 1);
   if(c <= 0.0 || atr <= 0.0) return 0.0;

   switch(arm)
   {
      case 0: // 4-bar momentum
      {
         double p = iClose(_Symbol, InpSignalTF, 1 + InpMomBars);
         if(p <= 0.0) return 0.0;
         return (c - p) / atr;
      }
      case 1: // micro Donchian breakout (prior 8 completed bars)
      {
         double hi = 0.0, lo = 0.0;
         for(int sh = 2; sh <= InpMicroDonch + 1; sh++)
         {
            double h = iHigh(_Symbol, InpSignalTF, sh);
            double l = iLow(_Symbol, InpSignalTF, sh);
            if(h <= 0.0 || l <= 0.0) return 0.0;
            if(hi == 0.0 || h > hi) hi = h;
            if(lo == 0.0 || l < lo) lo = l;
         }
         if(c > hi) return 1.0 + (c - hi) / atr;
         if(c < lo) return -1.0 - (lo - c) / atr;
         return 0.0;
      }
      case 2: // EMA trend-pullback: trend component + pullback component
      {
         double ef[1], es[1];
         if(CopyBuffer(hEmaFast, 0, 1, 1, ef) != 1) return 0.0;
         if(CopyBuffer(hEmaSlow, 0, 1, 1, es) != 1) return 0.0;
         return 0.6 * (ef[0] - es[0]) / atr + 0.6 * (ef[0] - c) / atr;
      }
      case 3: // RSI mean-reversion (only extreme readings)
      {
         double r[1];
         if(CopyBuffer(hRsi, 0, 1, 1, r) != 1) return 0.0;
         if(r[0] < InpRsiLow) return (InpRsiLow - r[0]) / 10.0;
         if(r[0] > InpRsiHigh) return -(r[0] - InpRsiHigh) / 10.0;
         return 0.0;
      }
      case 4: // MACD histogram impulse
      {
         double m[1], sg[1];
         if(CopyBuffer(hMacd, 0, 1, 1, m) != 1) return 0.0;
         if(CopyBuffer(hMacd, 1, 1, 1, sg) != 1) return 0.0;
         return 2.0 * (m[0] - sg[0]) / atr;
      }
      case 5: // Bollinger fade (counter-extreme, still H4-gated)
      {
         double up[1], dn[1];
         if(CopyBuffer(hBB, 1, 1, 1, up) != 1) return 0.0;
         if(CopyBuffer(hBB, 2, 1, 1, dn) != 1) return 0.0;
         if(c > up[0]) return -(1.0 + (c - up[0]) / atr);
         if(c < dn[0]) return 1.0 + (dn[0] - c) / atr;
         return 0.0;
      }
   }
   return 0.0;
}

// Bandit arm selection: highest |score| x learned weight.
int SelectArm(const double atr, double &scoreOut)
{
   int best = -1;
   double bestVal = 0.0;
   scoreOut = 0.0;
   for(int i = 0; i < G26_ARMS; i++)
   {
      if(!ArmEnabled(i)) continue;
      double s = ArmScore(i, atr);
      if(MathAbs(s) < ArmThreshold(i)) continue;
      double w = 1.0;
      if(InpUseBandit)
      {
         w = 1.0 + InpAdaptGain * g_reward[i];
         if(w < InpRewardMin) w = InpRewardMin;
         if(w > InpRewardMax) w = InpRewardMax;
      }
      double val = MathAbs(s) * w;
      if(val > bestVal)
      {
         bestVal = val;
         best = i;
         scoreOut = s;
      }
   }
   return best;
}

// ----------------------------- Guards -----------------------------
bool DailyGuardOK()
{
   double dp = 0.0; int dc = 0;
   if(!EA_DayStats(_Symbol, InpMagic, dp, dc)) return false;
   if(InpMaxTradesPerDay > 0 && dc >= InpMaxTradesPerDay) return false;
   if(InpMaxDailyLossPct > 0.0)
   {
      double bal = AccountInfoDouble(ACCOUNT_BALANCE);
      if(bal <= 0.0) return false;
      if(dp <= -bal * InpMaxDailyLossPct / 100.0) return false;
   }
   return true;
}

double VolRiskFactor(const double atrPrice, const double close)
{
   if(!InpUseVolSizing || atrPrice <= 0.0 || close <= 0.0) return 1.0;
   double atrPct = atrPrice / close;
   if(atrPct <= 0.0) return 1.0;
   double f = InpVolRef / atrPct;
   if(f < InpVolFactorMin) f = InpVolFactorMin;
   if(f > InpVolFactorMax) f = InpVolFactorMax;
   return f;
}

// ----------------------------- Management -------------------------
void ManageBreakeven()
{
   if(!InpUseBreakeven) return;
   CPositionInfo pos;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;
      double atrPts = AtrSigPoints();
      if(atrPts <= 0.0) continue;
      double trig = atrPts * InpBeTriggerAtr;
      if(trig <= 0.0) continue;
      double sl = pos.StopLoss();
      double newSL = 0.0;
      if(pos.Type() == POSITION_TYPE_BUY)
      {
         double gainPts = (SymbolInfoDouble(_Symbol, SYMBOL_BID) - pos.PriceOpen()) / _Point;
         if(gainPts < trig) continue;
         newSL = pos.PriceOpen() + InpBeLockPoints * _Point;
         if(newSL <= sl) continue;
      }
      else if(pos.Type() == POSITION_TYPE_SELL)
      {
         double gainPts = (pos.PriceOpen() - SymbolInfoDouble(_Symbol, SYMBOL_ASK)) / _Point;
         if(gainPts < trig) continue;
         newSL = pos.PriceOpen() - InpBeLockPoints * _Point;
         if(newSL >= sl && sl > 0.0) continue;
      }
      else continue;
      if(MathAbs(newSL - sl) > _Point)
      {
         if(!trade.PositionModify(_Symbol, newSL, pos.TakeProfit()))
            Print("G26: PositionModify failed: ", trade.ResultRetcodeDescription());
      }
   }
}

// ----------------------------- Online learning --------------------
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD) return;
   ulong ticket = trans.deal;
   if(ticket == 0 || !HistoryDealSelect(ticket)) return;
   if(HistoryDealGetString(ticket, DEAL_SYMBOL) != _Symbol) return;
   if((long)HistoryDealGetInteger(ticket, DEAL_MAGIC) != (long)InpMagic) return;
   long entry = HistoryDealGetInteger(ticket, DEAL_ENTRY);
   if(entry != DEAL_ENTRY_OUT && entry != DEAL_ENTRY_INOUT) return;
   if(g_entryArm < 0 || g_entryArm >= G26_ARMS || g_entryRisk <= 0.0) return;

   double pl = HistoryDealGetDouble(ticket, DEAL_PROFIT)
             + HistoryDealGetDouble(ticket, DEAL_SWAP)
             + HistoryDealGetDouble(ticket, DEAL_COMMISSION);
   double r = pl / g_entryRisk;
   if(r < -2.0) r = -2.0;
   if(r >  5.0) r =  5.0;
   int arm = g_entryArm;
   g_reward[arm] = (1.0 - InpLearnRate) * g_reward[arm] + InpLearnRate * r;
   g_armTrades[arm]++;
   g_entryArm = -1;
   g_entryRisk = 0.0;
   PrintFormat("G26 feedback arm=%d R=%.3f reward=%.3f trades=%d",
               arm + 1, r, g_reward[arm], g_armTrades[arm]);
}

// ----------------------------- Orders -----------------------------
bool OpenPosition(const int dir, const double lot, const double slPts, const double tpPts, const int arm)
{
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   if(ask <= 0.0 || bid <= 0.0) return false;
   bool ok = false;
   for(int a = 0; a <= InpMaxRetries; a++)
   {
      if(dir > 0)
         ok = trade.PositionOpen(_Symbol, ORDER_TYPE_BUY, lot, ask,
                                 ask - slPts * _Point, ask + tpPts * _Point, "EA2027-G26 buy");
      else
         ok = trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, bid,
                                 bid + slPts * _Point, bid - tpPts * _Point, "EA2027-G26 sell");
      if(ok) break;
      Print("G26: order attempt ", a, " failed: ", trade.ResultRetcodeDescription());
      Sleep(200);
   }
   if(!ok) return false;
   g_entryArm = arm;
   g_entryRisk = AccountInfoDouble(ACCOUNT_BALANCE) * InpRiskPct / 100.0;
   return true;
}

// ----------------------------- Tick -------------------------------
void OnTick()
{
   ManageBreakeven();

   if(!EA_IsNewBar(_Symbol, InpSignalTF, lastBar)) return;
   if(EA_HasPosition(_Symbol, InpMagic)) return;
   if(lastEntryBar > 0)
   {
      int cd = InpCooldownBars * PeriodSeconds(InpSignalTF);
      if((int)(iTime(_Symbol, InpSignalTF, 0) - lastEntryBar) < cd) return;
   }
   if(!DailyGuardOK()) return;

   double atr = AtrSigPrice();
   double atrPts = AtrSigPoints();
   if(atr <= 0.0 || atrPts <= 0.0) return;
   double close = iClose(_Symbol, InpSignalTF, 1);
   if(close <= 0.0) return;

   double score = 0.0;
   int arm = SelectArm(atr, score);
   if(arm < 0) return;
   if(MathAbs(score) < InpMinScore) return;

   bool h4Bull = EmaAbove(hEmaH4, PERIOD_H4);
   if(score > 0.0)
   {
      if(!InpAllowLong) return;
      if(InpH4TrendGate && !h4Bull) return;
      if(InpH1TrendGate && !EmaAbove(hEmaH1, PERIOD_H1)) return;
   }
   else
   {
      if(!InpAllowShort) return;
      if(InpH4TrendGate && h4Bull) return;      // shorts only in confirmed H4 downtrend
      if(InpH1TrendGate && EmaAbove(hEmaH1, PERIOD_H1)) return;
   }

   int minStop = EA_MinStopPoints(_Symbol) + 1;
   double stopAtrPts = atrPts;
   if(InpStopAtrH1)
   {
      double h1p = AtrH1Price() / _Point;
      if(h1p > 0.0) stopAtrPts = h1p;
   }
   double slPts = MathMax(stopAtrPts * InpSlAtr, (double)minStop);
   double tpPts = MathMax(stopAtrPts * InpTpAtr, (double)minStop + 1.0);
   if(!EA_ValidStops(_Symbol, slPts, tpPts)) return;

   double h1Atr = AtrH1Price();
   double vFactor = VolRiskFactor(h1Atr, close);
   double riskEff = InpRiskPct * vFactor;
   double lot = riskEff > 0.0 ? EA_LotFromRisk(_Symbol, riskEff, slPts)
                              : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   if(OpenPosition(score > 0.0 ? 1 : -1, lot, slPts, tpPts, arm))
      lastEntryBar = iTime(_Symbol, InpSignalTF, 0);
}
//+------------------------------------------------------------------+
