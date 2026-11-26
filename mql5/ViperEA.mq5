//+------------------------------------------------------------------+
//| VIPER EA - Momentum (M15) + Fibonacci 50-61.8% + gatillo M1       |
//| Sin indicadores. SIN límite de operaciones diarias.               |
//+------------------------------------------------------------------+
#property copyright "VIPER EA"
#property version   "1.00"
#property strict

#include <Trade/Trade.mqh>

input group "=== Ejecución ==="
input int    Orders_Per_Signal        = 1;      // 1 o 2
input double Fixed_Lot                = 0.01;
input bool   Use_Risk_Percent         = false;  // true = lote según % de riesgo y SL
input double Risk_Percent             = 1.0;
input int    Max_Slippage_Points      = 300;
input long   Magic                    = 770022;

input group "=== Salidas (puntos) ==="
input int    TakeProfit_Points        = 20000;
input int    StopLoss_Points          = 10000;
input int    TrailingStart_Points     = 5000;
input int    TrailingStep_Points      = 5000;
input int    TrailingDistance_Points  = 5000;
input int    TimeStop_Hours           = 4;

input group "=== Impulso M15 / Fibonacci ==="
input int    Impulse_Lookback         = 20;
input double Impulse_Body_Percent     = 60.0;   // si el DD es > 15%, sube a 70
input bool   Fib_Use_Body             = true;   // true = cuerpo de la vela, false = rango High-Low
input double Fib_Min                  = 0.5;
input double Fib_Max                  = 0.618;
input int    Setup_Expiry_Hours       = 4;

input group "=== Filtros ==="
input int    Max_Spread_Points        = 30;
input int    Start_Hour               = 8;      // GMT
input int    End_Hour                 = 17;     // GMT
input int    Friday_End_Hour          = 16;     // GMT

CTrade trade;

struct SSetup
{
   bool     active;
   int      dir;        // 1 compra, -1 venta
   double   zoneLo, zoneHi;
   double   invalid;    // precio que anula el setup
   datetime created;
};
SSetup g_setup;
datetime g_lastM15 = 0, g_lastM1 = 0;

//+------------------------------------------------------------------+
double Pt() { return SymbolInfoDouble(_Symbol, SYMBOL_POINT); }
int Digs()  { return (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS); }

bool InSession()
{
   MqlDateTime d; TimeToStruct(TimeGMT(), d);
   if(d.day_of_week < 1 || d.day_of_week > 5) return false;
   int e = (d.day_of_week == 5) ? Friday_End_Hour : End_Hour;
   return (d.hour >= Start_Hour && d.hour < e);
}

double CalcLot()
{
   double lot = Fixed_Lot;
   if(Use_Risk_Percent)
   {
      double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      if(tv > 0 && ts > 0)
         lot = AccountInfoDouble(ACCOUNT_BALANCE) * Risk_Percent / 100.0 / (StopLoss_Points * Pt() / ts * tv);
   }
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(step <= 0) step = 0.01;
   lot = MathFloor(lot / step) * step;
   lot = MathMax(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN), MathMin(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX), lot));
   return NormalizeDouble(lot, (int)MathMax(0, MathRound(-MathLog10(step))));
}

//+------------------------------------------------------------------+
//| Impulso M15 (vela cerrada, shift 1)                              |
//+------------------------------------------------------------------+
void DetectImpulse()
{
   double o = iOpen(_Symbol, PERIOD_M15, 1), c = iClose(_Symbol, PERIOD_M15, 1);
   double h = iHigh(_Symbol, PERIOD_M15, 1), l = iLow(_Symbol, PERIOD_M15, 1);
   double range = h - l;
   if(range <= 0) return;
   double body = MathAbs(c - o);
   if(body / range * 100.0 <= Impulse_Body_Percent) return;

   int ih = iHighest(_Symbol, PERIOD_M15, MODE_HIGH, Impulse_Lookback, 2);
   int il = iLowest(_Symbol, PERIOD_M15, MODE_LOW, Impulse_Lookback, 2);
   if(ih < 0 || il < 0) return;

   if(c > o && c > iHigh(_Symbol, PERIOD_M15, ih))             // impulso alcista
   {
      double top = Fib_Use_Body ? c : h, bot = Fib_Use_Body ? o : l, s = top - bot;
      g_setup.dir = 1;
      g_setup.zoneHi = top - Fib_Min * s;
      g_setup.zoneLo = top - Fib_Max * s;
      g_setup.invalid = bot;
   }
   else if(c < o && c < iLow(_Symbol, PERIOD_M15, il))         // impulso bajista
   {
      double top = Fib_Use_Body ? o : h, bot = Fib_Use_Body ? c : l, s = top - bot;
      g_setup.dir = -1;
      g_setup.zoneLo = bot + Fib_Min * s;
      g_setup.zoneHi = bot + Fib_Max * s;
      g_setup.invalid = top;
   }
   else return;

   g_setup.active = true;
   g_setup.created = TimeCurrent();
   PrintFormat("VIPER: impulso %s, zona %.*f - %.*f", g_setup.dir > 0 ? "alcista" : "bajista",
               Digs(), g_setup.zoneLo, Digs(), g_setup.zoneHi);
}

//+------------------------------------------------------------------+
//| Patrones M1 (vela cerrada shift 1 vs shift 2)                    |
//+------------------------------------------------------------------+
bool Pattern(int dir)
{
   double o = iOpen(_Symbol, PERIOD_M1, 1), c = iClose(_Symbol, PERIOD_M1, 1);
   double h = iHigh(_Symbol, PERIOD_M1, 1), l = iLow(_Symbol, PERIOD_M1, 1);
   double po = iOpen(_Symbol, PERIOD_M1, 2), pc = iClose(_Symbol, PERIOD_M1, 2);
   double range = h - l; if(range <= 0) return false;
   double body = MathAbs(c - o);
   double upW = h - MathMax(o, c), loW = MathMin(o, c) - l;

   if(dir > 0)
   {
      bool engulf = (po > pc) && (c > o) && (c >= po) && (o <= pc);
      bool pin = (loW >= 2.0 * body) && (loW >= 0.6 * range) && (upW <= 0.25 * range);
      return engulf || pin;
   }
   bool engulf = (po < pc) && (c < o) && (c <= po) && (o >= pc);
   bool pin = (upW >= 2.0 * body) && (upW >= 0.6 * range) && (loW <= 0.25 * range);
   return engulf || pin;
}

void OpenSignal(int dir)
{
   double ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK), bid = SymbolInfoDouble(_Symbol, SYMBOL_BID);
   double pt = Pt();
   double lot = CalcLot();
   trade.SetExpertMagicNumber(Magic);
   trade.SetDeviationInPoints(Max_Slippage_Points);
   for(int i = 0; i < Orders_Per_Signal; i++)
   {
      bool ok;
      if(dir > 0) ok = trade.Buy(lot, _Symbol, 0, NormalizeDouble(ask - StopLoss_Points * pt, Digs()),
                                 NormalizeDouble(ask + TakeProfit_Points * pt, Digs()), "VIPER");
      else        ok = trade.Sell(lot, _Symbol, 0, NormalizeDouble(bid + StopLoss_Points * pt, Digs()),
                                  NormalizeDouble(bid - TakeProfit_Points * pt, Digs()), "VIPER");
      if(!ok) PrintFormat("VIPER: fallo orden: %d %s", trade.ResultRetcode(), trade.ResultRetcodeDescription());
   }
}

void CheckTrigger()
{
   if(!g_setup.active) return;
   if(TimeCurrent() - g_setup.created > Setup_Expiry_Hours * 3600) { g_setup.active = false; return; }

   double c = iClose(_Symbol, PERIOD_M1, 1), l = iLow(_Symbol, PERIOD_M1, 1), h = iHigh(_Symbol, PERIOD_M1, 1);
   // anulación: cierre más allá del origen del impulso
   if((g_setup.dir > 0 && c < g_setup.invalid) || (g_setup.dir < 0 && c > g_setup.invalid)) { g_setup.active = false; return; }

   if(!InSession()) return;
   if((int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD) > Max_Spread_Points) return;

   bool touched = (l <= g_setup.zoneHi && h >= g_setup.zoneLo);   // la vela M1 tocó la zona
   if(!touched || !Pattern(g_setup.dir)) return;

   OpenSignal(g_setup.dir);
   g_setup.active = false;                                        // una entrada por impulso
}

//+------------------------------------------------------------------+
//| Gestión: trailing por pasos, time stop, cierre de sesión          |
//+------------------------------------------------------------------+
void ManagePositions()
{
   bool closeAll = !InSession();
   double pt = Pt();
   double stopsLvl = (SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) + 1) * pt;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != Magic) continue;

      if(closeAll || TimeCurrent() - (datetime)PositionGetInteger(POSITION_TIME) >= TimeStop_Hours * 3600)
      { trade.PositionClose(t); continue; }

      long type = PositionGetInteger(POSITION_TYPE);
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double sl = PositionGetDouble(POSITION_SL), tp = PositionGetDouble(POSITION_TP);
      double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
      double profit = (type == POSITION_TYPE_BUY ? bid - open : open - ask) / pt;   // puntos
      if(profit < TrailingStart_Points) continue;

      int k = (int)MathFloor((profit - TrailingStart_Points) / MathMax(1, TrailingStep_Points));
      double lockPts = MathMax(0.0, TrailingStart_Points + k * TrailingStep_Points - TrailingDistance_Points); // 0 = break-even
      double newSL;
      if(type == POSITION_TYPE_BUY)
      {
         newSL = NormalizeDouble(open + lockPts * pt, Digs());
         if(newSL <= sl || bid - newSL < stopsLvl) continue;
      }
      else
      {
         newSL = NormalizeDouble(open - lockPts * pt, Digs());
         if((sl > 0 && newSL >= sl) || newSL - ask < stopsLvl) continue;
      }
      trade.PositionModify(t, newSL, tp);       // el SL solo avanza, nunca retrocede
   }
}

//+------------------------------------------------------------------+
int OnInit()
{
   g_setup.active = false;
   trade.SetExpertMagicNumber(Magic);
   return INIT_SUCCEEDED;
}

void OnTick()
{
   ManagePositions();

   datetime m15 = iTime(_Symbol, PERIOD_M15, 0);
   if(m15 != g_lastM15) { g_lastM15 = m15; DetectImpulse(); }

   datetime m1 = iTime(_Symbol, PERIOD_M1, 0);
   if(m1 != g_lastM1) { g_lastM1 = m1; CheckTrigger(); }
}
//+------------------------------------------------------------------+
