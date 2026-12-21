//+------------------------------------------------------------------+
//| EA2027 indicator handle & buffer guard                            |
//| RAII-style handle registry plus validated CopyBuffer wrappers.    |
//| CopyBuffer always fills physical memory oldest-first; callers that |
//| want time-series indexing (dst[0] = newest) pass chrono=false.     |
//+------------------------------------------------------------------+
#ifndef __EA2027_INDICATOR_GUARD_MQH__
#define __EA2027_INDICATOR_GUARD_MQH__

#include <EA2027/MathGuard.mqh>

class CIndicatorGuard
{
private:
   int    m_handles[];
   int    m_count;
   string m_tag;

public:
   CIndicatorGuard(void) : m_count(0), m_tag("EA2027") {}

   CIndicatorGuard(const string tag) : m_count(0), m_tag(tag) {}

   ~CIndicatorGuard(void) { ReleaseAll(); }

   // Register a handle; logs and returns INVALID_HANDLE on creation failure.
   int Track(const int handle, const string name)
   {
      if(handle == INVALID_HANDLE)
      {
         PrintFormat("[%s] indicator handle failed: %s (err=%d)", m_tag, name, GetLastError());
         return INVALID_HANDLE;
      }
      if(ArraySize(m_handles) <= m_count) ArrayResize(m_handles, m_count + 8);
      m_handles[m_count] = handle;
      m_count++;
      return handle;
   }

   bool Valid(const int handle) const { return handle != INVALID_HANDLE; }
   int  Count(void) const { return m_count; }

   // Release every tracked handle. Idempotent; safe in OnDeinit and destructor.
   void ReleaseAll(void)
   {
      for(int i = 0; i < m_count; i++)
      {
         if(m_handles[i] != INVALID_HANDLE) IndicatorRelease(m_handles[i]);
      }
      m_count = 0;
      ArrayResize(m_handles, 0);
   }

   // Copy 'count' bars starting at 'start' (shift 0 = current bar).
   // chrono=true  -> dst[0] oldest, dst[count-1] newest (recommended)
   // chrono=false -> dst[0] newest, dst[count-1] oldest (MQL5 series view)
   bool Copy(const int handle, const int buffer, const int start,
             const int count, double &dst[], const bool chrono = true)
   {
      ArrayResize(dst, 0);
      if(!Valid(handle) || buffer < 0 || start < 0 || count <= 0) return false;
      if(ArrayResize(dst, count) != count) return false;
      ArraySetAsSeries(dst, false);
      int got = CopyBuffer(handle, buffer, start, count, dst);
      if(got != count)
      {
         ArrayResize(dst, 0);
         return false;
      }
      if(!EA_FiniteArray(dst))
      {
         ArrayResize(dst, 0);
         return false;
      }
      if(!chrono) ArraySetAsSeries(dst, true);
      return true;
   }

   // Convenience: read a single closed-bar value (shift >= 1 recommended).
   bool CopyValue(const int handle, const int buffer, const int shift, double &value)
   {
      value = 0.0;
      double tmp[];
      if(!Copy(handle, buffer, shift, 1, tmp, true)) return false;
      value = tmp[0];
      return true;
   }
};

#endif // __EA2027_INDICATOR_GUARD_MQH__
