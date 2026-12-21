//+------------------------------------------------------------------+
//| EA2027 ONNX inference wrapper                                     |
//| Hardened wrapper over MetaTrader 5 native ONNX API.               |
//| Adds input/output finiteness checks, shape validation, error       |
//| diagnostics and a consecutive-failure circuit breaker.            |
//|                                                                    |
//| Deterministic tester path: compile model bytes into an .mqh via    |
//| scripts\onnx_to_mqh.py and call LoadFromBuffer(). Agent sandboxes  |
//| reset MQL5\Files, so OnnxCreate(filename) is unreliable in tests.  |
//| All existing public method signatures are preserved.              |
//+------------------------------------------------------------------+
#ifndef __EA2027_ONNX_MODEL_MQH__
#define __EA2027_ONNX_MODEL_MQH__

#include <EA2027/MathGuard.mqh>

// MQL5 ONNX flags (from MQL5 standard headers).
#ifndef ONNX_DEFAULT
#define ONNX_DEFAULT                     0x0000
#endif
#ifndef ONNX_DEBUG_LOGS
#define ONNX_DEBUG_LOGS                  0x0001
#endif
#ifndef ONNX_FLOATING_POINT_OPTIMIZATION
#define ONNX_FLOATING_POINT_OPTIMIZATION 0x0002
#endif

class COnnxModel
{
private:
   long    m_handle;
   string  m_file;
   bool    m_ready;
   int     m_inCount;
   int     m_outCount;
   int     m_failStreak;
   int     m_failures;
   int     m_maxFailStreak;
   int     m_lastError;

   bool ValidShape(const long &shape[])
   {
      int n = ArraySize(shape);
      if(n <= 0 || n > 8) return false;
      int positive = 0;
      for(int i = 0; i < n; i++)
      {
         if(shape[i] < -1 || shape[i] > 100000000) return false;
         if(shape[i] > 0) positive++;
      }
      return positive > 0;
   }

   void RecordFailure(const int code, const string where)
   {
      m_lastError = code;
      m_failStreak++;
      m_failures++;
      PrintFormat("ONNX: %s failed (err=%d, streak=%d/%d)", where, code,
                  m_failStreak, m_maxFailStreak);
   }

public:
   COnnxModel(void) : m_handle(INVALID_HANDLE), m_file(""), m_ready(false),
                      m_inCount(0), m_outCount(0), m_failStreak(0),
                      m_failures(0), m_maxFailStreak(5), m_lastError(0) {}

   ~COnnxModel(void) { Release(); }

   // Load a .onnx file from MQL5/Files/ (sandbox-relative filename).
   // Prefer LoadFromBuffer() inside the strategy tester.
   bool Load(const string filename, const uint flags = ONNX_DEFAULT)
   {
      Release();
      if(filename == "")
      {
         Print("ONNX: empty filename");
         return false;
      }
      m_file = filename;
      m_handle = OnnxCreate(filename, flags);
      if(m_handle == INVALID_HANDLE)
      {
         m_lastError = GetLastError();
         PrintFormat("ONNX: OnnxCreate('%s') failed, err=%d", filename, m_lastError);
         return false;
      }
      m_inCount  = (int)OnnxGetInputCount(m_handle);
      m_outCount = (int)OnnxGetOutputCount(m_handle);
      if(m_inCount <= 0 || m_outCount <= 0)
      {
         PrintFormat("ONNX: invalid IO counts (%d in, %d out) for '%s'",
                     m_inCount, m_outCount, filename);
         Release();
         return false;
      }
      m_ready = true;
      PrintFormat("ONNX loaded '%s': %d input(s), %d output(s)", filename, m_inCount, m_outCount);
      return true;
   }

   // Load a .onnx model from an in-memory byte buffer (deterministic tester path).
   bool LoadFromBuffer(const uchar &modelBytes[], const uint flags = ONNX_DEFAULT)
   {
      Release();
      int bytes = ArraySize(modelBytes);
      if(bytes <= 0)
      {
         Print("ONNX: empty model buffer");
         return false;
      }
      m_file = "<buffer>";
      m_handle = OnnxCreateFromBuffer(modelBytes, flags);
      if(m_handle == INVALID_HANDLE)
      {
         m_lastError = GetLastError();
         PrintFormat("ONNX: OnnxCreateFromBuffer failed, err=%d", m_lastError);
         return false;
      }
      m_inCount  = (int)OnnxGetInputCount(m_handle);
      m_outCount = (int)OnnxGetOutputCount(m_handle);
      if(m_inCount <= 0 || m_outCount <= 0)
      {
         PrintFormat("ONNX: invalid IO counts (%d in, %d out)", m_inCount, m_outCount);
         Release();
         return false;
      }
      m_ready = true;
      PrintFormat("ONNX loaded from buffer (%d bytes): %d input(s), %d output(s)",
                  bytes, m_inCount, m_outCount);
      return true;
   }

   bool IsReady(void) const { return m_ready; }
   int  InputCount(void) const { return m_inCount; }
   int  OutputCount(void) const { return m_outCount; }
   string ModelName(void) const { return m_file; }
   int  LastError(void) const { return m_lastError; }
   int  FailureCount(void) const { return m_failures; }
   int  FailStreak(void) const { return m_failStreak; }
   bool Healthy(void) const { return m_ready && m_failStreak < m_maxFailStreak; }

   void SetMaxFailStreak(const int limit) { m_maxFailStreak = MathMax(1, limit); }
   void ResetFailures(void) { m_failStreak = 0; m_lastError = 0; }

   // Pin the batch dimension of a dynamic input to 1, e.g. shape[] = {1, 8}.
   bool SetInputShape(const uint index, const long &shape[])
   {
      if(!m_ready) return false;
      if((int)index >= m_inCount || !ValidShape(shape))
      {
         PrintFormat("ONNX: invalid input shape index=%u", index);
         return false;
      }
      if(!OnnxSetInputShape(m_handle, index, shape))
      {
         RecordFailure(GetLastError(), "OnnxSetInputShape");
         return false;
      }
      return true;
   }

   bool SetOutputShape(const uint index, const long &shape[])
   {
      if(!m_ready) return false;
      if((int)index >= m_outCount || !ValidShape(shape))
      {
         PrintFormat("ONNX: invalid output shape index=%u", index);
         return false;
      }
      if(!OnnxSetOutputShape(m_handle, index, shape))
      {
         RecordFailure(GetLastError(), "OnnxSetOutputShape");
         return false;
      }
      return true;
   }

   // Single-input / single-output inference with flat float arrays.
   // Rejects empty or non-finite tensors and opens the circuit breaker after
   // m_maxFailStreak consecutive failures to prevent runaway bad inference.
   bool Predict(const float &inputs[], float &outputs[])
   {
      if(!m_ready)
      {
         Print("ONNX: Predict called before Load");
         return false;
      }
      if(m_failStreak >= m_maxFailStreak)
      {
         if(m_failStreak == m_maxFailStreak)
            PrintFormat("ONNX: circuit breaker open after %d consecutive failures", m_failStreak);
         m_failStreak++;
         return false;
      }
      int nIn = ArraySize(inputs);
      int nOut = ArraySize(outputs);
      if(nIn <= 0 || nOut <= 0)
      {
         PrintFormat("ONNX: empty tensor (in=%d, out=%d)", nIn, nOut);
         return false;
      }
      if(!EA_FiniteFloatArray(inputs))
      {
         Print("ONNX: non-finite input tensor rejected");
         RecordFailure(-1, "input_finite_check");
         return false;
      }
      if(!OnnxRun(m_handle, ONNX_DEFAULT, inputs, outputs))
      {
         RecordFailure(GetLastError(), "OnnxRun");
         return false;
      }
      if(!EA_FiniteFloatArray(outputs))
      {
         RecordFailure(-2, "output_finite_check");
         return false;
      }
      m_failStreak = 0;
      return true;
   }

   void Release(void)
   {
      if(m_handle != INVALID_HANDLE)
      {
         OnnxRelease(m_handle);
         m_handle = INVALID_HANDLE;
      }
      m_ready = false;
      m_inCount = 0;
      m_outCount = 0;
      m_failStreak = 0;
      m_lastError = 0;
   }
};

#endif // __EA2027_ONNX_MODEL_MQH__
