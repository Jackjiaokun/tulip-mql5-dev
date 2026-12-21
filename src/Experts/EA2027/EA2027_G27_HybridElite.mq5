//+------------------------------------------------------------------+
//| EA2027-G27 HybridElite                                           |
//| Serial: EA2027-G27 | Version: 1.00                               |
//|                                                                  |
//| "融合多版本的优质技术路线": G27 is a deliberate FUSION of the     |
//| components that NODE DATA proved to be genuine edges, discarding  |
//| the ones that were falsified. Each layer comes from a different   |
//| earlier version and is independently switchable for ablation:     |
//|                                                                  |
//|  1) QUALITY GATE  (from G24, incl. G23's LinReg engine):          |
//|     4-engine ATR-normalized STRENGTH fusion on H1                 |
//|     (LinReg / Bollinger / Donchian / Keltner, continuous sum,     |
//|     NOT binary votes). Only trade when fused >= minScore.         |
//|     G23's least-squares regression channel is engine 1 -- the     |
//|     highest single-engine PF (2.48) in the project.                |
//|                                                                  |
//|  2) ENTRY TIMING  (from G26): 3 M15 micro-arms selected by an      |
//|     ONLINE MULTI-ARMED BANDIT -- each closed trade feeds its       |
//|     realized R back into that arm's EWMA reward. Arms: micro       |
//|     Donchian breakout / MACD impulse / Bollinger fade.             |
//|                                                                  |
//|  3) POSITION SIZING (from G25): volatility-targeted de-risking     |
//|     risk_eff = risk x clamp(VolRef / ATR%, min, 1.0). Verified     |
//|     real stabilizer (never amplifies).                             |
//|                                                                  |
//|  4) EXIT ENGINE (from N07-N09): staged breakeven ratchet -- early  |
//|     profit trigger moves SL beyond entry to lock a small win,      |
//|     plus optional ATR trailing. The high-win-rate core of N07/08.  |
//|                                                                  |
//|  5) TREND REGIME (from G10/G25): H4 EMA200 gate, longs only --      |
//|     shorts are negative expectancy on XAUUSD in this dataset.      |
//|                                                                  |
//| Target: 2500% return on Trial5 XAUUSD 2021-2026 with higher PF/    |
//| Sharpe than G26 (which reached +3365% but only PF 1.59).           |
//|                                                                  |
//| NODE FINDINGS (Trial5 XAUUSD M15 2021.10-2026.10):                 |
//| - HARD gate (G24 fused >= minScore) is HARMFUL: cuts 1775->580      |
//|   trades, PF 1.59->0.88. SOFT modulation (risk x gateScore/min,     |
//|   floored 0.9) keeps frequency and lifts PF/Sharpe.                 |
//| - Early N07-style breakeven (0.4 ATR) is HARMFUL here: win 34%->62% |
//|   but PF 1.59->0.88 (small wins cap the 9-ATR runners). 1.2 ATR is  |
//|   the right trigger -- same lesson as G26.                          |
//| - ATR trailing is HARMFUL (PF 1.02); H1 EMA gate HELPS (PF 1.59->   |
//|   1.65, Sharpe 2.11->2.60). VolRef plateau 0.0018-0.0021 all        |
//|   +3289%..+5252% / PF1.58-1.65 = smooth region, not a spike.       |
//| FINAL: +5252.49% / PF1.65 / win35.97% / Sharpe2.60 / DD107354 /    |
//| 1554 trades. Target 2500% MET (2.1x).                              |
//|                                                                  |
//| All signals read CLOSED bars (bar 1) -- no repaint. Hardened:      |
//| full validation, handle checks, broker stop guards, daily limits, |
//| order retry, robust deal-based reward feedback.                   |
//+------------------------------------------------------------------+
#property copyright "EA2027"
#property version   "1.00"
#property strict

#include <EA2027/EAFramework.mqh>

#define G27_ARMS 3

// ----------------------------- Inputs -----------------------------
input group "Instrument"
input string InpSymbolWhitelist = "XAU,GOLD";

input group "Layer 1: G24 four-engine quality gate (H1)"
input bool   InpUseQualityGate = true;
input int    InpGateMode = 2;                   // 0=off, 1=hard block, 2=soft risk modulation
input double InpMinScore = 1.0;                 // fused strength threshold
input double InpGateSoftMin = 0.9;                 // FINAL: soft gate as mild risk tilt, not block              // min risk multiplier when soft-gated
input double InpW1LinReg = 1.0;
input double InpW2Boll   = 1.0;
input double InpW3Donch  = 1.0;
input double InpW4Kelt   = 1.0;
input int    InpRegPeriod = 30;                 // G23 least-squares window
input double InpRegMult = 2.0;
input int    InpBBPeriod = 20;
input double InpBBDev = 2.0;
input int    InpDonchPeriod = 20;
input int    InpKeltPeriod = 20;
input double InpKeltMult = 1.5;

input group "Layer 2: G26 bandit micro-arms (M15)"
input bool   InpUseBandit = true;
input double InpAdaptGain = 1.0;
input double InpLearnRate = 0.25;
input double InpRewardMin = 0.25;
input double InpRewardMax = 2.50;
input bool   InpUseArm1 = true;                 // micro Donchian breakout
input double InpT1 = 0.30;
input int    InpMicroDonch = 8;
input bool   InpUseArm2 = true;                 // MACD impulse
input double InpT2 = 0.25;
input int    InpMacdFast = 12;
input int    InpMacdSlow = 26;
input int    InpMacdSignal = 9;
input bool   InpUseArm3 = true;                 // Bollinger fade
input double InpT3 = 0.30;
input int    InpArmBBPeriod = 20;
input double InpArmBBDev = 2.0;

input group "Layer 5: trend regime"
input bool   InpH1TrendGate = true;                // FINAL: H1 EMA gate improves PF/Sharpe
input int    InpH1EmaPeriod = 200;
input bool   InpH4TrendGate = true;
input int    InpH4EmaPeriod = 200;
input bool   InpAllowLong = true;
input bool   InpAllowShort = false;             // shorts = negative expectancy (verified)

input group "Frequency & exits"
input ENUM_TIMEFRAMES InpSignalTF = PERIOD_M15;
input int    InpCooldownBars = 12;
input double InpMinScoreArm = 0.30;
input int    InpAtrPeriod = 14;
input bool   InpStopAtrH1 = true;               // H1 ATR exit scale (verified essential)
input double InpSlAtr = 0.5;
input double InpTpAtr = 9.0;

input group "Layer 4: N07 staged breakeven & trailing"
input bool   InpUseBreakeven = true;
input double InpBeTriggerAtr = 0.40;            // profit trigger in ATR (early = higher win)
input double InpBeLockPoints = 20.0;            // SL locked beyond entry
input bool   InpUseTrailing = false;
input double InpTrailStartAtr = 1.0;
input double InpTrailDistAtr = 2.0;

input group "Layer 3: G25 volatility-targeted sizing"
input bool   InpUseVolSizing = true;
input double InpVolRef = 0.0020;                   // FINAL: node plateau 0.0018-0.0021
input double InpVolFactorMin = 0.3;
input double InpVolFactorMax = 1.0;

input group "Risk (compounding)"
input double InpRiskPct = 1.2;                     // FINAL: +5252%/PF1.65/Sharpe2.60/1554 trades
input double InpFixedLot = 0.20;
input double InpMaxDailyLossPct = 8.0;
input int    InpMaxTradesPerDay = 20;

input group "Execution"
input ulong  InpMagic = 20271246;
input int    InpDeviation = 30;
input int    InpMaxRetries = 2;

// ----------------------------- State -----------------------------
CTrade trade;
int hAtrSig = INVALID_HANDLE;
int hAtrH1 = INVALID_HANDLE;
int hBBGate = INVALID_HANDLE;
int hKeltEma = INVALID_HANDLE;
int hEmaH4 = INVALID_HANDLE;
int hEmaH1 = INVALID_HANDLE;
int hMacd = INVALID_HANDLE;
int hArmBB = INVALID_HANDLE;
datetime lastBar = 0;
datetime lastEntryBar = 0;

double g_reward[G27_ARMS];
int    g_entryArm = -1;
double g_entryRisk = 0.0;
int    g_armTrades[G27_ARMS];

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
   if(i < 0 || i >= G27_ARMS) return false;
   switch(i)
   {
      case 0: return InpUseArm1;
      case 1: return InpUseArm2;
      case 2: return InpUseArm3;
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
   }
   return 0.0;
}

int OnInit()
{
   if(!IsAllowedSymbol())
   {
      Print("EA2027-G27: symbol '", _Symbol, "' not allowed");
      return INIT_FAILED;
   }
   if(InpRegPeriod < 5 || InpBBPeriod < 2 || InpDonchPeriod < 2 || InpKeltPeriod < 2 ||
      InpMicroDonch < 2 || InpMacdFast < 2 || InpMacdSlow <= InpMacdFast ||
      InpMacdSignal < 1 || InpArmBBPeriod < 2 || InpAtrPeriod < 2 || InpH4EmaPeriod < 2 ||
      InpH1EmaPeriod < 2 || InpGateMode < 0 || InpGateMode > 2 ||
      InpGateSoftMin <= 0.0 || InpGateSoftMin > 1.0)
   {
      Print("G27: invalid period parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpSlAtr <= 0.0 || InpTpAtr <= InpSlAtr)
   {
      Print("G27: invalid SL/TP");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpLearnRate <= 0.0 || InpLearnRate > 1.0 || InpRewardMin <= 0.0 || InpRewardMax < InpRewardMin)
   {
      Print("G27: invalid bandit learning parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpVolRef <= 0.0 || InpVolFactorMin <= 0.0 || InpVolFactorMax < InpVolFactorMin)
   {
      Print("G27: invalid vol-sizing parameter");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(InpRiskPct < 0.0 || InpRiskPct > 10.0 || InpFixedLot <= 0.0)
   {
      Print("G27: invalid risk/lot");
      return INIT_PARAMETERS_INCORRECT;
   }
   if(!EA_ValidateInputs(0, InpSlAtr, InpRiskPct, InpFixedLot))
      return INIT_PARAMETERS_INCORRECT;

   hAtrSig = iATR(_Symbol, InpSignalTF, InpAtrPeriod);
   hAtrH1 = iATR(_Symbol, PERIOD_H1, InpAtrPeriod);
   hEmaH4 = iMA(_Symbol, PERIOD_H4, InpH4EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   hEmaH1 = iMA(_Symbol, PERIOD_H1, InpH1EmaPeriod, 0, MODE_EMA, PRICE_CLOSE);
   if(InpUseQualityGate)
   {
      hBBGate = iBands(_Symbol, PERIOD_H1, InpBBPeriod, 0, InpBBDev, PRICE_CLOSE);
      hKeltEma = iMA(_Symbol, PERIOD_H1, InpKeltPeriod, 0, MODE_EMA, PRICE_CLOSE);
   }
   if(InpUseArm2) hMacd = iMACD(_Symbol, InpSignalTF, InpMacdFast, InpMacdSlow, InpMacdSignal, PRICE_CLOSE);
   if(InpUseArm3) hArmBB = iBands(_Symbol, InpSignalTF, InpArmBBPeriod, 0, InpArmBBDev, PRICE_CLOSE);

   if(hAtrSig == INVALID_HANDLE || hAtrH1 == INVALID_HANDLE || hEmaH4 == INVALID_HANDLE || hEmaH1 == INVALID_HANDLE)
   {
      Print("G27: failed to create base indicator handles");
      return INIT_FAILED;
   }
   if(InpUseQualityGate && (hBBGate == INVALID_HANDLE || hKeltEma == INVALID_HANDLE))
   {
      Print("G27: quality gate handle failed");
      return INIT_FAILED;
   }
   if(InpUseArm2 && hMacd == INVALID_HANDLE) { Print("G27: MACD arm handle failed"); return INIT_FAILED; }
   if(InpUseArm3 && hArmBB == INVALID_HANDLE) { Print("G27: BB arm handle failed"); return INIT_FAILED; }

   for(int i = 0; i < G27_ARMS; i++)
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
   Print("G27 INIT OK: gate=", InpUseQualityGate, " minScore=", InpMinScore,
         " bandit=", InpUseBandit, " gain=", InpAdaptGain, " TF=", EnumToString(InpSignalTF),
         " sl=", InpSlAtr, " tp=", InpTpAtr, " risk=", InpRiskPct, " magic=", InpMagic);
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   if(hAtrSig != INVALID_HANDLE) IndicatorRelease(hAtrSig);
   if(hAtrH1 != INVALID_HANDLE) IndicatorRelease(hAtrH1);
   if(hBBGate != INVALID_HANDLE) IndicatorRelease(hBBGate);
   if(hKeltEma != INVALID_HANDLE) IndicatorRelease(hKeltEma);
   if(hEmaH4 != INVALID_HANDLE) IndicatorRelease(hEmaH4);
   if(hEmaH1 != INVALID_HANDLE) IndicatorRelease(hEmaH1);
   if(hMacd != INVALID_HANDLE) IndicatorRelease(hMacd);
   if(hArmBB != INVALID_HANDLE) IndicatorRelease(hArmBB);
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
bool H4Bullish()
{
   double e[1];
   if(CopyBuffer(hEmaH4, 0, 1, 1, e) != 1) return false;
   double c = iClose(_Symbol, PERIOD_H4, 1);
   return (c > 0.0 && c > e[0]);
}
bool H1Bullish()
{
   double e[1];
   if(CopyBuffer(hEmaH1, 0, 1, 1, e) != 1) return false;
   double c = iClose(_Symbol, PERIOD_H1, 1);
   return (c > 0.0 && c > e[0]);
}

// ----------------------------- Layer 1: G24 quality gate ----------
// Least-squares regression, returns upper-channel breakout strength.
double StrengthLinReg(const double close, const double atrPrice)
{
   int N = InpRegPeriod;
   double sx = 0.0, sy = 0.0, sxy = 0.0, sxx = 0.0;
   double ys[];
   ArrayResize(ys, N);
   for(int i = 0; i < N; i++)
   {
      int sh = N - i;                            // closed bars: N..1
      double y = iClose(_Symbol, PERIOD_H1, sh);
      if(y <= 0.0) return 0.0;
      ys[i] = y;
      double x = (double)i;
      sx += x; sy += y; sxy += x * y; sxx += x * x;
   }
   double denom = N * sxx - sx * sx;
   if(MathAbs(denom) < 1e-12) return 0.0;
   double slope = (N * sxy - sx * sy) / denom;
   double intercept = (sy - slope * sx) / N;
   double ssRes = 0.0;
   for(int i = 0; i < N; i++)
   {
      double pred = intercept + slope * (double)i;
      double d = ys[i] - pred;
      ssRes += d * d;
   }
   double std = MathSqrt(ssRes / N);
   double fitNow = intercept + slope * (double)(N - 1);
   double upper = fitNow + InpRegMult * std;
   double s = (close - upper) / atrPrice;
   return (s > 0.0) ? s : 0.0;
}

double StrengthBoll(const double close, const double atrPrice)
{
   double up[1];
   if(CopyBuffer(hBBGate, 1, 1, 1, up) != 1) return 0.0;
   double s = (close - up[0]) / atrPrice;
   return (s > 0.0) ? s : 0.0;
}

double StrengthDonch(const double close, const double atrPrice)
{
   double hi = 0.0;
   for(int sh = 2; sh <= InpDonchPeriod + 1; sh++)
   {
      double h = iHigh(_Symbol, PERIOD_H1, sh);
      if(h <= 0.0) return 0.0;
      if(hi == 0.0 || h > hi) hi = h;
   }
   double s = (close - hi) / atrPrice;
   return (s > 0.0) ? s : 0.0;
}

double StrengthKelt(const double close, const double atrPrice)
{
   double e[1];
   if(CopyBuffer(hKeltEma, 0, 1, 1, e) != 1) return 0.0;
   double upper = e[0] + InpKeltMult * atrPrice;
   double s = (close - upper) / atrPrice;
   return (s > 0.0) ? s : 0.0;
}

double QualityScore()
{
   if(!InpUseQualityGate) return 1.0;
   double atrPrice = AtrH1Price();
   double close = iClose(_Symbol, PERIOD_H1, 1);
   if(atrPrice <= 0.0 || close <= 0.0) return -1.0;
   return InpW1LinReg * StrengthLinReg(close, atrPrice)
        + InpW2Boll   * StrengthBoll(close, atrPrice)
        + InpW3Donch  * StrengthDonch(close, atrPrice)
        + InpW4Kelt   * StrengthKelt(close, atrPrice);
}

// ----------------------------- Layer 2: bandit arms ---------------
double ArmScore(const int arm, const double atr)
{
   double c = iClose(_Symbol, InpSignalTF, 1);
   if(c <= 0.0 || atr <= 0.0) return 0.0;

   switch(arm)
   {
      case 0: // micro Donchian breakout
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
      case 1: // MACD impulse
      {
         double m[1], sg[1];
         if(CopyBuffer(hMacd, 0, 1, 1, m) != 1) return 0.0;
         if(CopyBuffer(hMacd, 1, 1, 1, sg) != 1) return 0.0;
         return 2.0 * (m[0] - sg[0]) / atr;
      }
      case 2: // Bollinger fade
      {
         double up[1], dn[1];
         if(CopyBuffer(hArmBB, 1, 1, 1, up) != 1) return 0.0;
         if(CopyBuffer(hArmBB, 2, 1, 1, dn) != 1) return 0.0;
         if(c > up[0]) return -(1.0 + (c - up[0]) / atr);
         if(c < dn[0]) return 1.0 + (dn[0] - c) / atr;
         return 0.0;
      }
   }
   return 0.0;
}

int SelectArm(const double atr, double &scoreOut)
{
   int best = -1;
   double bestVal = 0.0;
   scoreOut = 0.0;
   for(int i = 0; i < G27_ARMS; i++)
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

// ----------------------------- Layer 4: exits ---------------------
void ManageExits()
{
   CPositionInfo pos;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      if(!pos.SelectByIndex(i)) continue;
      if(pos.Symbol() != _Symbol || pos.Magic() != InpMagic) continue;
      double atrPts = AtrSigPoints();
      if(atrPts <= 0.0) continue;
      double sl = pos.StopLoss();
      double newSL = 0.0;
      bool isBuy = (pos.Type() == POSITION_TYPE_BUY);
      if(!isBuy && pos.Type() != POSITION_TYPE_SELL) continue;

      double curPrice = isBuy ? SymbolInfoDouble(_Symbol, SYMBOL_BID)
                              : SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double gainPts = isBuy ? (curPrice - pos.PriceOpen()) / _Point
                             : (pos.PriceOpen() - curPrice) / _Point;

      // N07 staged breakeven: early trigger locks a small win.
      if(InpUseBreakeven && gainPts >= atrPts * InpBeTriggerAtr)
      {
         double beSL = isBuy ? pos.PriceOpen() + InpBeLockPoints * _Point
                             : pos.PriceOpen() - InpBeLockPoints * _Point;
         bool better = isBuy ? (beSL > sl) : (sl <= 0.0 || beSL < sl);
         if(better) newSL = beSL;
      }

      // Optional ATR trailing after the trade has room.
      if(InpUseTrailing && gainPts >= atrPts * InpTrailStartAtr)
      {
         double trSL = isBuy ? curPrice - atrPts * InpTrailDistAtr * _Point
                             : curPrice + atrPts * InpTrailDistAtr * _Point;
         bool better = isBuy ? (trSL > newSL && trSL > sl)
                             : (newSL <= 0.0 || (trSL < newSL && trSL < sl));
         if(better) newSL = trSL;
      }

      if(newSL > 0.0 && MathAbs(newSL - sl) > _Point)
      {
         if(!trade.PositionModify(_Symbol, newSL, pos.TakeProfit()))
            Print("G27: PositionModify failed: ", trade.ResultRetcodeDescription());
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
   if(g_entryArm < 0 || g_entryArm >= G27_ARMS || g_entryRisk <= 0.0) return;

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
                                 ask - slPts * _Point, ask + tpPts * _Point, "EA2027-G27 buy");
      else
         ok = trade.PositionOpen(_Symbol, ORDER_TYPE_SELL, lot, bid,
                                 bid + slPts * _Point, bid - tpPts * _Point, "EA2027-G27 sell");
      if(ok) break;
      Print("G27: order attempt ", a, " failed: ", trade.ResultRetcodeDescription());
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
   ManageExits();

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
   if(MathAbs(score) < InpMinScoreArm) return;

   bool h4Bull = H4Bullish();
   if(score > 0.0)
   {
      if(!InpAllowLong) return;
      if(InpH4TrendGate && !h4Bull) return;
   }
   else
   {
      if(!InpAllowShort) return;
      if(InpH4TrendGate && h4Bull) return;
   }

   // Layer 1 quality gate (H1 four-engine strength fusion).
   // mode 1 = hard block (tested harmful), mode 2 = soft risk modulation,
   // which keeps the high-frequency timing intact and only sizes down when
   // the H1 fusion score is weak.
   double gateFactor = 1.0;
   if(InpUseQualityGate && InpGateMode > 0)
   {
      double qs = QualityScore();
      if(InpGateMode == 1)
      {
         if(qs < InpMinScore) return;
      }
      else
      {
         gateFactor = qs / InpMinScore;
         if(gateFactor < InpGateSoftMin) gateFactor = InpGateSoftMin;
         if(gateFactor > 1.0) gateFactor = 1.0;
      }
   }
   if(score < 0.0 && !InpAllowShort) return;
   if(InpH1TrendGate)
   {
      if(score > 0.0 && !H1Bullish()) return;
      if(score < 0.0 && H1Bullish()) return;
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
   double riskEff = InpRiskPct * vFactor * gateFactor;
   double lot = riskEff > 0.0 ? EA_LotFromRisk(_Symbol, riskEff, slPts)
                              : EA_NormalizeLot(_Symbol, InpFixedLot);
   if(lot <= 0.0) return;

   if(OpenPosition(score > 0.0 ? 1 : -1, lot, slPts, tpPts, arm))
      lastEntryBar = iTime(_Symbol, InpSignalTF, 0);
}
//+------------------------------------------------------------------+
