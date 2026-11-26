//+------------------------------------------------------------------+
//| WOLF EA - Winning Order Liquidity Finder                          |
//| Caza de liquidez fractal + entrada por momentum + canasta + panel |
//| Sin indicadores. Sin martingala ni promediado a la contra.        |
//+------------------------------------------------------------------+
#property copyright "WOLF EA"
#property version   "1.00"
#property strict

#include <Trade/Trade.mqh>

input group "=== Filtros de entorno ==="
input int    Max_Spread_Points        = 70;
input int    Max_Slippage_Points      = 300;
input int    Trade_Start_Hour         = 8;     // GMT
input int    Trade_End_Hour           = 17;    // GMT
input int    Friday_Close_Hour        = 16;    // GMT

input group "=== Capital y salidas ==="
input bool   Use_Compounding          = true;
input double Risk_Percent_Per_Order   = 0.5;   // % balance por orden (vs. SL estructural)
input double Fixed_Lot                = 0.01;
input double Equity_Stop_Percent      = 4.0;   // % balance, pérdida flotante de la canasta
input int    Cooldown_Hours           = 1;
input double Trailing_Start_Percent   = 1.5;
input double Trailing_Distance_Percent= 1.0;

input group "=== Entrada ==="
input int    Rebound_Points           = 20;    // rebote desde el extremo del barrido
input int    Stop_Offset_Points       = 10;    // distancia de la "orden stop" virtual
input int    Trigger_Timeout_Sec      = 30;
input int    Sweep_Timeout_Min        = 30;    // si no hay rebote, se descarta el barrido
input int    SL_Buffer_Points         = 50;    // SL = extremo del barrido -/+ buffer
input int    Orders_Per_Burst         = 2;

input group "=== Niveles de liquidez ==="
input int    MN_Bars                  = 12;
input int    W1_Bars                  = 52;
input int    D1_Bars                  = 100;
input int    H4_Bars                  = 50;
input int    M15_Lookback             = 300;
input int    M15_MinRange_Points      = 1500;  // 150 pips
input int    M15_Tolerance_Points     = 150;   // tolerancia doble techo/suelo
input int    M15_MinSep_Bars          = 6;
input int    Asian_Valid_Until_Hour   = 10;    // GMT, ventana para operar el barrido asiático
input int    Level_Rest_Hours         = 6;     // un nivel barrido no se reutiliza durante X horas

input group "=== General ==="
input long   Magic                    = 770011;

#define PFX "WOLF_"

struct SLevel { double price; bool isLow; string name; };

CTrade   trade;
SLevel   g_levels[];
int      g_n = 0;
double   g_usedPrice[];
datetime g_usedTime[];

// Estado de caza
int      g_dir = 0;            // 1 = barrido de mínimo (compra), -1 = barrido de máximo (venta)
double   g_extreme = 0;
double   g_levelPrice = 0;
string   g_levelName = "";
datetime g_sweepTime = 0;
bool     g_armed = false;
double   g_trigPrice = 0;
datetime g_trigTime = 0;

// Estado de canasta
bool     g_basket = false;
double   g_basketBal = 0;
double   g_peakPct = 0;
datetime g_cooldownUntil = 0;
datetime g_lastLevelBuild = 0;

//+------------------------------------------------------------------+
double Pt() { return SymbolInfoDouble(_Symbol, SYMBOL_POINT); }

int HourGMT(int &dow)
{
   MqlDateTime d; TimeToStruct(TimeGMT(), d);
   dow = d.day_of_week;
   return d.hour;
}

bool InSession()
{
   int dow; int h = HourGMT(dow);
   if(dow < 1 || dow > 5) return false;
   int endH = (dow == 5) ? Friday_Close_Hour : Trade_End_Hour;
   return (h >= Trade_Start_Hour && h < endH);
}

int SpreadPoints() { return (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD); }

//+------------------------------------------------------------------+
//| Niveles                                                          |
//+------------------------------------------------------------------+
void AddLevel(double price, bool isLow, string name)
{
   if(price <= 0) return;
   for(int i = 0; i < g_n; i++)
      if(g_levels[i].isLow == isLow && MathAbs(g_levels[i].price - price) <= 10 * Pt()) return;
   ArrayResize(g_levels, g_n + 1);
   g_levels[g_n].price = price; g_levels[g_n].isLow = isLow; g_levels[g_n].name = name;
   g_n++;
}

void AddHL(ENUM_TIMEFRAMES tf, int bars, string nm)
{
   int ih = iHighest(_Symbol, tf, MODE_HIGH, bars, 1);
   int il = iLowest(_Symbol, tf, MODE_LOW, bars, 1);
   if(ih >= 0) AddLevel(iHigh(_Symbol, tf, ih), false, nm);
   if(il >= 0) AddLevel(iLow(_Symbol, tf, il), true, nm);
}

void AddM15Doubles()
{
   MqlRates r[]; ArraySetAsSeries(r, true);
   int n = CopyRates(_Symbol, PERIOD_M15, 1, M15_Lookback, r);
   if(n < 30) return;
   const int S = 3;
   int sl[], sh[]; int nl = 0, nh = 0;
   for(int i = S; i < n - S; i++)
   {
      bool isL = true, isH = true;
      for(int k = 1; k <= S; k++)
      {
         if(r[i].low  > r[i-k].low  || r[i].low  > r[i+k].low)  isL = false;
         if(r[i].high < r[i-k].high || r[i].high < r[i+k].high) isH = false;
      }
      if(isL) { ArrayResize(sl, nl + 1); sl[nl++] = i; }
      if(isH) { ArrayResize(sh, nh + 1); sh[nh++] = i; }
   }
   double tol = M15_Tolerance_Points * Pt();
   double minR = M15_MinRange_Points * Pt();
   // Dobles suelos
   for(int a = 0; a < nl; a++)
      for(int b = a + 1; b < nl; b++)
      {
         int ia = sl[a], ib = sl[b];
         if(ib - ia < M15_MinSep_Bars) continue;
         if(MathAbs(r[ia].low - r[ib].low) > tol) continue;
         double mx = 0;
         for(int k = ia; k <= ib; k++) mx = MathMax(mx, r[k].high);
         double lo = MathMin(r[ia].low, r[ib].low);
         if(mx - lo >= minR) AddLevel(lo, true, "M15 DB");
      }
   // Dobles techos
   for(int a = 0; a < nh; a++)
      for(int b = a + 1; b < nh; b++)
      {
         int ia = sh[a], ib = sh[b];
         if(ib - ia < M15_MinSep_Bars) continue;
         if(MathAbs(r[ia].high - r[ib].high) > tol) continue;
         double mn = DBL_MAX;
         for(int k = ia; k <= ib; k++) mn = MathMin(mn, r[k].low);
         double hi = MathMax(r[ia].high, r[ib].high);
         if(hi - mn >= minR) AddLevel(hi, false, "M15 DT");
      }
}

void AddAsian()
{
   datetime g = TimeGMT();
   MqlDateTime d; TimeToStruct(g, d);
   if(d.hour < Trade_Start_Hour || d.hour >= Asian_Valid_Until_Hour) return;
   datetime gmid = g - (g % 86400);
   int off = (int)(MathRound((double)(TimeCurrent() - g) / 900.0) * 900.0);
   datetime t0 = gmid + off, t1 = gmid + 7 * 3600 + off - 1;
   double h[], l[];
   int nh = CopyHigh(_Symbol, PERIOD_M15, t0, t1, h);
   int nl = CopyLow(_Symbol, PERIOD_M15, t0, t1, l);
   if(nh <= 0 || nl <= 0) return;
   AddLevel(h[ArrayMaximum(h)], false, "ASIA H");
   AddLevel(l[ArrayMinimum(l)], true,  "ASIA L");
}

color LevelColor(string nm)
{
   if(StringFind(nm, "MN") == 0) return clrMagenta;
   if(StringFind(nm, "W1") == 0) return clrOrange;
   if(StringFind(nm, "D1") == 0) return clrGold;
   if(StringFind(nm, "H4") == 0) return clrDodgerBlue;
   if(StringFind(nm, "ASIA") == 0) return clrSilver;
   return clrLimeGreen;
}

void DrawLevels()
{
   ObjectsDeleteAll(0, PFX "L_");
   for(int i = 0; i < g_n; i++)
   {
      string nm = PFX "L_" + IntegerToString(i);
      if(!ObjectCreate(0, nm, OBJ_HLINE, 0, 0, g_levels[i].price)) continue;
      ObjectSetInteger(0, nm, OBJPROP_COLOR, LevelColor(g_levels[i].name));
      ObjectSetInteger(0, nm, OBJPROP_STYLE, STYLE_DOT);
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
      ObjectSetString(0, nm, OBJPROP_TEXT, g_levels[i].name + (g_levels[i].isLow ? " (low)" : " (high)"));
   }
}

void BuildLevels()
{
   g_n = 0;
   AddHL(PERIOD_MN1, MN_Bars, "MN");
   AddHL(PERIOD_W1,  W1_Bars, "W1");
   AddHL(PERIOD_D1,  D1_Bars, "D1");
   AddHL(PERIOD_H4,  H4_Bars, "H4");
   AddM15Doubles();
   AddAsian();
   g_lastLevelBuild = TimeCurrent();
   DrawLevels();
}

bool IsUsed(double price)
{
   datetime now = TimeCurrent();
   for(int i = 0; i < ArraySize(g_usedPrice); i++)
      if(MathAbs(g_usedPrice[i] - price) <= 10 * Pt() && now - g_usedTime[i] < Level_Rest_Hours * 3600) return true;
   return false;
}

void MarkUsed(double price)
{
   int n = ArraySize(g_usedPrice);
   ArrayResize(g_usedPrice, n + 1); ArrayResize(g_usedTime, n + 1);
   g_usedPrice[n] = price; g_usedTime[n] = TimeCurrent();
}

//+------------------------------------------------------------------+
//| Posiciones / canasta                                             |
//+------------------------------------------------------------------+
int BasketInfo(double &pnl)
{
   pnl = 0; int c = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != Magic) continue;
      pnl += PositionGetDouble(POSITION_PROFIT) + PositionGetDouble(POSITION_SWAP);
      c++;
   }
   return c;
}

void CloseAll()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong t = PositionGetTicket(i);
      if(t == 0) continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol || PositionGetInteger(POSITION_MAGIC) != Magic) continue;
      trade.PositionClose(t);
   }
}

double CalcLot(double slDist)
{
   double lot = Fixed_Lot;
   if(Use_Compounding)
   {
      double tv = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_VALUE);
      double ts = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
      if(tv > 0 && ts > 0 && slDist > 0)
      {
         double lossPerLot = slDist / ts * tv;
         lot = AccountInfoDouble(ACCOUNT_BALANCE) * Risk_Percent_Per_Order / 100.0 / lossPerLot;
      }
   }
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   double mn = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double mx = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   if(step <= 0) step = 0.01;
   lot = MathFloor(lot / step) * step;
   lot = MathMax(mn, MathMin(mx, lot));
   int dig = (int)MathMax(0, MathRound(-MathLog10(step)));
   return NormalizeDouble(lot, dig);
}

void DrawArrow(int dir, double price)
{
   string nm = PFX "A_" + IntegerToString((long)TimeCurrent()) + "_" + IntegerToString(dir);
   ObjectCreate(0, nm, OBJ_ARROW, 0, TimeCurrent(), price);
   ObjectSetInteger(0, nm, OBJPROP_ARROWCODE, dir > 0 ? 233 : 234);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, dir > 0 ? clrLime : clrRed);
   ObjectSetInteger(0, nm, OBJPROP_WIDTH, 2);
}

void ResetSweep() { g_dir = 0; g_armed = false; g_extreme = 0; g_levelPrice = 0; g_levelName = ""; }

void FireBurst()
{
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double pt = Pt();
   int digits = (int)SymbolInfoInteger(_Symbol, SYMBOL_DIGITS);
   double minDist = (SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) + SpreadPoints() + 5) * pt;
   double entry = g_dir > 0 ? ask : bid;
   double sl = g_dir > 0 ? g_extreme - SL_Buffer_Points * pt : g_extreme + SL_Buffer_Points * pt;
   if(MathAbs(entry - sl) < minDist) sl = g_dir > 0 ? entry - minDist : entry + minDist;
   sl = NormalizeDouble(sl, digits);
   double lot = CalcLot(MathAbs(entry - sl));

   trade.SetExpertMagicNumber(Magic);
   trade.SetDeviationInPoints(Max_Slippage_Points);
   g_basketBal = AccountInfoDouble(ACCOUNT_BALANCE);   // balance congelado
   g_peakPct = 0;
   int opened = 0;
   for(int i = 0; i < Orders_Per_Burst; i++)
   {
      bool ok = g_dir > 0 ? trade.Buy(lot, _Symbol, 0, sl, 0, "WOLF " + g_levelName)
                          : trade.Sell(lot, _Symbol, 0, sl, 0, "WOLF " + g_levelName);
      if(ok) opened++;
      else PrintFormat("WOLF: fallo orden %d: %d %s", i + 1, trade.ResultRetcode(), trade.ResultRetcodeDescription());
   }
   if(opened > 0) { g_basket = true; DrawArrow(g_dir, entry); }
   MarkUsed(g_levelPrice);
   ResetSweep();
}

void ManageBasket(double pnl)
{
   if(g_basketBal <= 0) g_basketBal = AccountInfoDouble(ACCOUNT_BALANCE);
   double pct = pnl / g_basketBal * 100.0;
   if(pct > g_peakPct) g_peakPct = pct;

   if(pct <= -Equity_Stop_Percent)
   {
      CloseAll();
      g_cooldownUntil = TimeCurrent() + Cooldown_Hours * 3600;
      PrintFormat("WOLF: Equity Stop %.2f%% -> cooldown %dh", pct, Cooldown_Hours);
      return;
   }
   if(g_peakPct >= Trailing_Start_Percent)
   {
      double stopLvl = g_peakPct - Trailing_Distance_Percent;
      if(pct <= stopLvl)
      {
         CloseAll();
         PrintFormat("WOLF: Trailing cierre %.2f%% (pico %.2f%%)", pct, g_peakPct);
      }
   }
}

//+------------------------------------------------------------------+
//| Caza                                                             |
//+------------------------------------------------------------------+
void DetectSweep(double bid)
{
   for(int i = 0; i < g_n; i++)
   {
      if(IsUsed(g_levels[i].price)) continue;
      if(g_levels[i].isLow && bid < g_levels[i].price) { g_dir = 1; }
      else if(!g_levels[i].isLow && bid > g_levels[i].price) { g_dir = -1; }
      else continue;
      g_extreme = bid; g_levelPrice = g_levels[i].price; g_levelName = g_levels[i].name;
      g_sweepTime = TimeCurrent(); g_armed = false;
      return;
   }
}

void Hunt()
{
   double bid = SymbolInfoDouble(_Symbol, SYMBOL_BID), ask = SymbolInfoDouble(_Symbol, SYMBOL_ASK);
   double pt = Pt();

   if(g_dir == 0) { DetectSweep(bid); return; }

   if(TimeCurrent() - g_sweepTime > Sweep_Timeout_Min * 60 && !g_armed) { ResetSweep(); return; }

   if(g_armed)
   {
      if(TimeCurrent() - g_trigTime > Trigger_Timeout_Sec) { ResetSweep(); return; }  // cancela y espera próximo barrido
      if(g_dir > 0)
      {
         if(bid < g_extreme) { g_extreme = bid; g_armed = false; return; }
         if(ask >= g_trigPrice) FireBurst();
      }
      else
      {
         if(bid > g_extreme) { g_extreme = bid; g_armed = false; return; }
         if(bid <= g_trigPrice) FireBurst();
      }
      return;
   }

   if(g_dir > 0)
   {
      if(bid < g_extreme) g_extreme = bid;
      else if(bid - g_extreme >= Rebound_Points * pt)
      { g_armed = true; g_trigPrice = ask + Stop_Offset_Points * pt; g_trigTime = TimeCurrent(); }
   }
   else
   {
      if(bid > g_extreme) g_extreme = bid;
      else if(g_extreme - bid >= Rebound_Points * pt)
      { g_armed = true; g_trigPrice = bid - Stop_Offset_Points * pt; g_trigTime = TimeCurrent(); }
   }
}

//+------------------------------------------------------------------+
//| Dashboard                                                        |
//+------------------------------------------------------------------+
void PutLine(int row, string txt, color clr = clrWhite)
{
   string nm = PFX "T" + IntegerToString(row);
   if(ObjectFind(0, nm) < 0)
   {
      ObjectCreate(0, nm, OBJ_LABEL, 0, 0, 0);
      ObjectSetInteger(0, nm, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, nm, OBJPROP_XDISTANCE, 20);
      ObjectSetInteger(0, nm, OBJPROP_YDISTANCE, 28 + row * 18);
      ObjectSetInteger(0, nm, OBJPROP_FONTSIZE, 9);
      ObjectSetString(0, nm, OBJPROP_FONT, "Consolas");
      ObjectSetInteger(0, nm, OBJPROP_SELECTABLE, false);
   }
   ObjectSetString(0, nm, OBJPROP_TEXT, txt);
   ObjectSetInteger(0, nm, OBJPROP_COLOR, clr);
}

void UpdateDashboard()
{
   string bg = PFX "BG";
   if(ObjectFind(0, bg) < 0)
   {
      ObjectCreate(0, bg, OBJ_RECTANGLE_LABEL, 0, 0, 0);
      ObjectSetInteger(0, bg, OBJPROP_CORNER, CORNER_LEFT_UPPER);
      ObjectSetInteger(0, bg, OBJPROP_XDISTANCE, 10);
      ObjectSetInteger(0, bg, OBJPROP_YDISTANCE, 20);
      ObjectSetInteger(0, bg, OBJPROP_XSIZE, 320);
      ObjectSetInteger(0, bg, OBJPROP_YSIZE, 250);
      ObjectSetInteger(0, bg, OBJPROP_BGCOLOR, C'20,20,28');
      ObjectSetInteger(0, bg, OBJPROP_BORDER_TYPE, BORDER_FLAT);
      ObjectSetInteger(0, bg, OBJPROP_COLOR, clrDimGray);
      ObjectSetInteger(0, bg, OBJPROP_SELECTABLE, false);
   }
   double pnl; int cnt = BasketInfo(pnl);
   double bal = (g_basket && g_basketBal > 0) ? g_basketBal : AccountInfoDouble(ACCOUNT_BALANCE);
   double pct = cnt > 0 ? pnl / bal * 100.0 : 0;
   datetime now = TimeCurrent();

   string st; color sc = clrLime;
   if(now < g_cooldownUntil)              { st = "COOLDOWN"; sc = clrOrange; }
   else if(!InSession())                  { st = "FUERA DE HORARIO"; sc = clrGray; }
   else if(SpreadPoints() > Max_Spread_Points) { st = "SPREAD ALTO"; sc = clrRed; }
   else if(cnt > 0)                       { st = "EN OPERACION"; sc = clrAqua; }
   else if(g_armed)                       { st = "GATILLO ARMADO"; sc = clrYellow; }
   else if(g_dir != 0)                    { st = "BARRIDO: " + g_levelName; sc = clrYellow; }
   else                                   { st = "ACTIVO (cazando)"; }

   int cdMin = now < g_cooldownUntil ? (int)MathCeil((g_cooldownUntil - now) / 60.0) : 0;
   string trail; color tc = clrGray;
   if(cnt == 0) trail = "Inactivo";
   else if(g_peakPct >= Trailing_Start_Percent)
   { trail = StringFormat("ACTIVO, cierra en %.2f%%", g_peakPct - Trailing_Distance_Percent); tc = clrLime; }
   else trail = StringFormat("Inactivo (inicia %.1f%%)", Trailing_Start_Percent);

   PutLine(0, "WOLF EA", clrGold);
   PutLine(1, "Estado : " + st, sc);
   PutLine(2, "GMT    : " + TimeToString(TimeGMT(), TIME_DATE | TIME_SECONDS));
   PutLine(3, StringFormat("Spread : %d pts (max %d)", SpreadPoints(), Max_Spread_Points),
           SpreadPoints() > Max_Spread_Points ? clrRed : clrWhite);
   PutLine(4, "Cooldown: " + (cdMin > 0 ? IntegerToString(cdMin) + " min" : "no"), cdMin > 0 ? clrOrange : clrWhite);
   PutLine(5, StringFormat("Ordenes: %d", cnt));
   PutLine(6, StringFormat("PnL    : %.2f $ (%.2f%%)", pnl, pct), pnl >= 0 ? clrLime : clrTomato);
   PutLine(7, StringFormat("Max PnL: %.2f%%", cnt > 0 ? g_peakPct : 0.0));
   PutLine(8, "Trailing: " + trail, tc);
   PutLine(9, StringFormat("Dist. Equity Stop: %.2f%% (de %.1f%%)", cnt > 0 ? Equity_Stop_Percent + pct : Equity_Stop_Percent, Equity_Stop_Percent));
   PutLine(10, StringFormat("Niveles activos: %d", g_n));
   ChartRedraw();
}

//+------------------------------------------------------------------+
//| Eventos                                                          |
//+------------------------------------------------------------------+
int OnInit()
{
   trade.SetExpertMagicNumber(Magic);
   trade.SetDeviationInPoints(Max_Slippage_Points);
   double pnl;
   if(BasketInfo(pnl) > 0) { g_basket = true; g_basketBal = AccountInfoDouble(ACCOUNT_BALANCE); }
   BuildLevels();
   EventSetTimer(1);
   UpdateDashboard();
   return INIT_SUCCEEDED;
}

void OnDeinit(const int reason)
{
   EventKillTimer();
   ObjectsDeleteAll(0, PFX);
}

void OnTimer()
{
   if(TimeCurrent() - g_lastLevelBuild >= 900) BuildLevels();   // refresco cada 15 min
   UpdateDashboard();
}

void OnTick()
{
   double pnl; int cnt = BasketInfo(pnl);

   if(cnt > 0)
   {
      g_basket = true;
      if(!InSession()) { CloseAll(); return; }          // cierre de sesión (gane o pierda)
      ManageBasket(pnl);
      return;
   }
   if(g_basket) { g_basket = false; g_peakPct = 0; }     // canasta cerrada

   if(!InSession()) { ResetSweep(); return; }
   if(TimeCurrent() < g_cooldownUntil) return;
   if(SpreadPoints() > Max_Spread_Points) return;
   Hunt();
}
//+------------------------------------------------------------------+
