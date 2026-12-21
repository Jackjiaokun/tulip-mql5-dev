//+------------------------------------------------------------------+
//| EA2027 pre-trade risk guard                                       |
//| Centralises spread, symbol readiness, exposure, daily loss,        |
//| equity drawdown brake and post-loss cooldown checks.               |
//| Default values are conservative and do not alter legacy EAs unless |
//| they explicitly opt in by including this header.                   |
//|                                                                    |
//| Design note: MT5 strategy-tester agents reset MQL5\Files and may   |
//| not expose full deal history; history-based checks degrade         |
//| gracefully instead of blocking all trades.                         |
//+------------------------------------------------------------------+
#ifndef __EA2027_RISK_GUARD_MQH__
#define __EA2027_RISK_GUARD_MQH__

#include <EA2027/EAFramework.mqh>

class CEA_RiskGuard
{
private:
   string   m_tag;
   double   m_peakEquity;
   double   m_maxDailyLossPct;   // 0 = disabled
   double   m_maxDrawdownPct;    // 0 = disabled
   int      m_maxPositions;      // 0 = unlimited
   int      m_maxSpreadPoints;   // 0 = unlimited
   int      m_cooldownBars;      // 0 = disabled
   int      m_lossStreak;
   datetime m_cooldownUntil;
   bool     m_enabled;

public:
   CEA_RiskGuard(void)
      : m_tag("EA2027"), m_peakEquity(0.0), m_maxDailyLossPct(0.0),
        m_maxDrawdownPct(0.0), m_maxPositions(0), m_maxSpreadPoints(0),
        m_cooldownBars(0), m_lossStreak(0), m_cooldownUntil(0), m_enabled(true) {}

   void Init(const string tag,
             const double maxDailyLossPct = 0.0,
             const double maxDrawdownPct  = 0.0,
             const int    maxPositions    = 0,
             const int    maxSpreadPoints = 0,
             const int    cooldownBars    = 0)
   {
      m_tag             = tag;
      m_maxDailyLossPct = EA_Clamp(maxDailyLossPct, 0.0, 100.0);
      m_maxDrawdownPct  = EA_Clamp(maxDrawdownPct,  0.0, 100.0);
      m_maxPositions    = MathMax(0, maxPositions);
      m_maxSpreadPoints = MathMax(0, maxSpreadPoints);
      m_cooldownBars    = MathMax(0, cooldownBars);
      m_lossStreak      = 0;
      m_cooldownUntil   = 0;
      m_peakEquity      = AccountInfoDouble(ACCOUNT_EQUITY);
      m_enabled         = true;
   }

   void SetEnabled(const bool enabled) { m_enabled = enabled; }
   void Reset(void)
   {
      m_lossStreak = 0;
      m_cooldownUntil = 0;
      m_peakEquity = AccountInfoDouble(ACCOUNT_EQUITY);
   }

   void RecordLoss(void)
   {
      m_lossStreak++;
      if(m_cooldownBars > 0)
         m_cooldownUntil = TimeCurrent() + (datetime)(PeriodSeconds(PERIOD_CURRENT) * m_cooldownBars);
   }

   void RecordProfit(void)
   {
      m_lossStreak = 0;
      m_cooldownUntil = 0;
   }

   double DrawdownPct(void) { return EA_EquityDrawdownPct(m_peakEquity); }
   int    LossStreak(void) const { return m_lossStreak; }

   // Full pre-trade gate. reason receives a short diagnostic tag on failure.
   bool CanOpen(const string symbol, const ulong magic,
                const double lot, string &reason)
   {
      reason = "ok";
      if(!m_enabled) { reason = "disabled"; return false; }
      if(!EA_SymbolReady(symbol)) { reason = "symbol_not_ready"; return false; }
      if(!EA_SpreadOk(symbol, m_maxSpreadPoints)) { reason = "spread"; return false; }
      if(!EA_IsFinite(lot) || lot <= 0.0) { reason = "invalid_lot"; return false; }

      if(m_maxPositions > 0 && EA_CountPositions(symbol, magic) >= m_maxPositions)
      {
         reason = "max_positions";
         return false;
      }
      if(m_cooldownUntil > 0 && TimeCurrent() < m_cooldownUntil)
      {
         reason = "cooldown";
         return false;
      }
      if(m_maxDrawdownPct > 0.0 && DrawdownPct() >= m_maxDrawdownPct)
      {
         reason = "equity_dd_brake";
         return false;
      }
      if(m_maxDailyLossPct > 0.0)
      {
         double balance = AccountInfoDouble(ACCOUNT_BALANCE);
         double dayProfit = 0.0;
         int dayCount = 0;
         if(EA_DayStats(symbol, magic, dayProfit, dayCount) && balance > 0.0)
         {
            if(dayProfit < 0.0 && (-dayProfit) / balance * 100.0 >= m_maxDailyLossPct)
            {
               reason = "daily_loss";
               return false;
            }
         }
      }
      return true;
   }

   string Status(void)
   {
      return StringFormat("[%s] risk: dd=%.2f%% streak=%d cooldown=%s",
                          m_tag, DrawdownPct(), m_lossStreak,
                          (m_cooldownUntil > TimeCurrent()) ? "on" : "off");
   }
};

#endif // __EA2027_RISK_GUARD_MQH__
