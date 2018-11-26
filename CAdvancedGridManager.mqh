//+------------------------------------------------------------------+
//|                                         CAdvancedGridManager.mqh |
//|                                  Copyright 2026, Antigravity AI  |
//|                                                                  |
//| DESCRIÇÃO E USO:                                                 |
//| Classe avançada para gerenciamento de Grid e DCA (Dollar Cost    |
//| Averaging). Automatiza a recuperação de posições negativas ao    |
//| abrir novos níveis baseados em distâncias Fixas ou Dinâmicas     |
//| (ATR - Volatilidade Real). Gerencia o Take Profit Global da      |
//| cesta de ordens pelo Preço Médio (Breakeven Matemático) e escala |
//| os lotes dos novos níveis dinamicamente.                         |
//|                                                                  |
//| COMO USAR:                                                       |
//| 1. Inclua: #include "CAdvancedGridManager.mqh"                   |
//| 2. Instancie: CAdvancedGridManager grid;                         |
//| 3. Inicialize: grid.Init(_Symbol, InpMagic);                     |
//| 4. Configure: grid.SetGridATR(1.5, 14, PERIOD_H1, 1.5, 5, 200);  |
//| 5. Chame no OnTick(): grid.Update();                             |
//+------------------------------------------------------------------+
#ifndef CADVANCED_GRID_MANAGER_MQH
#define CADVANCED_GRID_MANAGER_MQH

#include <Trade\Trade.mqh>
#include <Trade\PositionInfo.mqh>
#include <Trade\SymbolInfo.mqh>

//+------------------------------------------------------------------+
//| ENUMERAÇÕES                                                      |
//+------------------------------------------------------------------+
enum ENUM_GRID_MODE
{
   GRID_FIXED, // Distância fixa em pontos entre os níveis do grid
   GRID_ATR    // Distância dinâmica baseada no multiplicador do ATR
};

//+------------------------------------------------------------------+
//| CLASSE: CAdvancedGridManager                                     |
//+------------------------------------------------------------------+
class CAdvancedGridManager
{
private:
   string               m_symbol;
   long                 m_magic;
   CSymbolInfo          m_sym;
   CTrade               m_trade;
   
   bool                 m_active;
   ENUM_GRID_MODE       m_mode;
   
   // Parâmetros de Níveis e Lotes
   int                  m_max_levels;          // Máximo de ordens no total (Ex: 5)
   double               m_lot_multiplier;      // Multiplicador do Lote Inicial (Ex: 2.0 para Martingale Grid)
   int                  m_basket_tp_points;    // Take Profit Global da cesta em pontos (acima do preço médio)
   
   // Parâmetros GRID_FIXED
   double               m_fixed_distance_pts;
   
   // Parâmetros GRID_ATR
   int                  m_atr_handle;
   double               m_atr_multiplier;
   
   // Anti-spam para não enviar múltiplas ordens no mesmo tick
   datetime             m_last_action_time;

   //+---------------------------------------------------------------+
   //| NORMALIZAÇÃO DO LOTE (Limites da Corretora)                   |
   //+---------------------------------------------------------------+
   double NormalizeLot(double lot)
   {
      double min_lot = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MIN);
      double max_lot = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_MAX);
      double step    = SymbolInfoDouble(m_symbol, SYMBOL_VOLUME_STEP);
      
      double calc = MathRound(lot / step) * step;
      if(calc < min_lot) calc = min_lot;
      if(calc > max_lot) calc = max_lot;
      return NormalizeDouble(calc, 2);
   }

   //+---------------------------------------------------------------+
   //| OBTÉM A DISTÂNCIA DINÂMICA DO ATR                             |
   //+---------------------------------------------------------------+
   double GetATRDistance()
   {
      if(m_atr_handle == INVALID_HANDLE) return m_fixed_distance_pts * m_sym.Point(); // Fallback de segurança
      
      double atr[];
      ArraySetAsSeries(atr, true);
      if(CopyBuffer(m_atr_handle, 0, 1, 1, atr) > 0)
      {
         // O ATR retorna a volatilidade bruta no preço (ex: 0.00150).
         // Multiplicamos pelo fator de expansão que o usuário deseja.
         return atr[0] * m_atr_multiplier; 
      }
      return m_fixed_distance_pts * m_sym.Point();
   }

   //+---------------------------------------------------------------+
   //| FECHA UMA CESTA ESPECÍFICA (Compras ou Vendas)                |
   //+---------------------------------------------------------------+
   void CloseBasket(ENUM_POSITION_TYPE type)
   {
      for(int i = PositionsTotal() - 1; i >= 0; i--)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         
         if(PositionGetString(POSITION_SYMBOL) == m_symbol && 
            PositionGetInteger(POSITION_MAGIC) == m_magic &&
            PositionGetInteger(POSITION_TYPE) == type)
         {
            m_trade.PositionClose(ticket);
         }
      }
   }

   //+---------------------------------------------------------------+
   //| PROCESSA A LÓGICA DE GRID PARA UMA DIREÇÃO                    |
   //+---------------------------------------------------------------+
   void ProcessBasket(ENUM_POSITION_TYPE type)
   {
      int count = 0;
      double extreme_price = (type == POSITION_TYPE_BUY) ? 9999999.0 : 0.0; 
      datetime extreme_time = 0;
      
      double total_volume = 0;
      double total_value = 0; 
      double first_lot = 0;
      datetime first_time = 0;
      
      // 1. Varrer todas as posições da direção atual
      for(int i = 0; i < PositionsTotal(); i++)
      {
         ulong ticket = PositionGetTicket(i);
         if(ticket == 0 || !PositionSelectByTicket(ticket)) continue;
         
         if(PositionGetString(POSITION_SYMBOL) == m_symbol && 
            PositionGetInteger(POSITION_MAGIC) == m_magic &&
            PositionGetInteger(POSITION_TYPE) == type)
         {
            count++;
            double price = PositionGetDouble(POSITION_PRICE_OPEN);
            double vol = PositionGetDouble(POSITION_VOLUME);
            datetime time = (datetime)PositionGetInteger(POSITION_TIME);
            
            total_volume += vol;
            total_value += price * vol;
            
            // Acha o preço extremo (A Compra mais baixa ou a Venda mais alta = último grid)
            if(type == POSITION_TYPE_BUY && price < extreme_price) 
            { 
               extreme_price = price; 
               extreme_time = time; 
            }
            if(type == POSITION_TYPE_SELL && price > extreme_price) 
            { 
               extreme_price = price; 
               extreme_time = time; 
            }
            
            // Acha o primeiro lote original para usar de base matemática
            if(first_time == 0 || time < first_time)
            {
               first_time = time;
               first_lot = vol;
            }
         }
      }
      
      if(count == 0) return; // Nenhuma posição aberta
      
      // 2. Calcula Preço Médio (Breakeven Ponderado)
      double average_price = total_value / total_volume;
      m_sym.RefreshRates();
      
      double current_price_close = (type == POSITION_TYPE_BUY) ? m_sym.Bid() : m_sym.Ask();
      double profit_points = 0;
      
      if(type == POSITION_TYPE_BUY) profit_points = (current_price_close - average_price) / m_sym.Point();
      if(type == POSITION_TYPE_SELL) profit_points = (average_price - current_price_close) / m_sym.Point();
      
      // 3. Checagem de Take Profit Global da Cesta
      if(profit_points >= m_basket_tp_points)
      {
         CloseBasket(type);
         return; // Sai pois tudo foi fechado
      }
      
      // 4. Lógica de Expansão de Nível (Grid DCA)
      if(count < m_max_levels)
      {
         double current_price_open = (type == POSITION_TYPE_BUY) ? m_sym.Ask() : m_sym.Bid();
         double req_distance = 0;
         
         if(m_mode == GRID_FIXED) req_distance = m_fixed_distance_pts * m_sym.Point();
         else req_distance = GetATRDistance();
         
         bool should_open = false;
         
         // Se o preço atual andou contra o extremo pela distância mínima exigida
         if(type == POSITION_TYPE_BUY && current_price_open <= (extreme_price - req_distance)) should_open = true;
         if(type == POSITION_TYPE_SELL && current_price_open >= (extreme_price + req_distance)) should_open = true;
         
         if(should_open)
         {
            // Proteção Anti-spam: Evita abrir grid no mesmo segundo/tick se a corretora demorar responder
            if(TimeCurrent() >= extreme_time + 5 && TimeCurrent() >= m_last_action_time + 5)
            {
               // Calcula o próximo lote multiplicando o PRIMEIRO lote aberto
               double next_lot = first_lot * MathPow(m_lot_multiplier, count);
               next_lot = NormalizeLot(next_lot);
               
               if(type == POSITION_TYPE_BUY) m_trade.Buy(next_lot, m_symbol);
               if(type == POSITION_TYPE_SELL) m_trade.Sell(next_lot, m_symbol);
               
               m_last_action_time = TimeCurrent();
            }
         }
      }
   }

public:
                     CAdvancedGridManager() : m_active(false), m_atr_handle(INVALID_HANDLE), m_last_action_time(0) {}
                    ~CAdvancedGridManager() 
                    {
                        if(m_atr_handle != INVALID_HANDLE) IndicatorRelease(m_atr_handle);
                    }
                    
   void              Init(string symbol, long magic)
   {
      m_symbol = symbol;
      m_magic  = magic;
      m_sym.Name(symbol);
      m_sym.Refresh();
      
      // Desabilita as mensagens pop-up nativas da CTrade para performance
      m_trade.SetExpertMagicNumber(magic);
      m_trade.SetTypeFillingBySymbol(symbol); // Evita erro 10030 em brokers com filling restrito
   }

   //+---------------------------------------------------------------+
   //| CONFIGURAR MODO DE DISTÂNCIA FIXA                             |
   //+---------------------------------------------------------------+
   void              SetGridFixed(double distance_points, double lot_multiplier, int max_levels, int basket_tp_points)
   {
      m_active             = true;
      m_mode               = GRID_FIXED;
      m_fixed_distance_pts = distance_points;
      m_lot_multiplier     = lot_multiplier;
      m_max_levels         = max_levels;
      m_basket_tp_points   = basket_tp_points;
      
      if(m_atr_handle != INVALID_HANDLE) 
      {
         IndicatorRelease(m_atr_handle);
         m_atr_handle = INVALID_HANDLE;
      }
   }

   //+---------------------------------------------------------------+
   //| CONFIGURAR MODO DINÂMICO POR VOLATILIDADE (ATR)               |
   //+---------------------------------------------------------------+
   void              SetGridATR(double atr_multiplier, int atr_period, ENUM_TIMEFRAMES atr_tf, double lot_multiplier, int max_levels, int basket_tp_points)
   {
      m_active             = true;
      m_mode               = GRID_ATR;
      m_atr_multiplier     = atr_multiplier;
      m_lot_multiplier     = lot_multiplier;
      m_max_levels         = max_levels;
      m_basket_tp_points   = basket_tp_points;
      
      // Fallback estético apenas se o handle falhar
      m_fixed_distance_pts = 100; 
      
      if(m_atr_handle == INVALID_HANDLE)
      {
         m_atr_handle = iATR(m_symbol, atr_tf, atr_period);
      }
   }

   //+---------------------------------------------------------------+
   //| DESLIGAR GRID TOTALMENTE                                      |
   //+---------------------------------------------------------------+
   void              Disable()
   {
      m_active = false;
   }

   //+---------------------------------------------------------------+
   //| ATUALIZAÇÃO (CHAMAR NO ONTICK)                                |
   //+---------------------------------------------------------------+
   void              Update()
   {
      if(!m_active) return;
      
      // O Grid gerencia cestas de Compra e Venda separadamente
      ProcessBasket(POSITION_TYPE_BUY);
      ProcessBasket(POSITION_TYPE_SELL);
   }
};

#endif
