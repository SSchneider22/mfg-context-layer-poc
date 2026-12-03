-- 部品調達・生産管理・製造のサンプルデータ（DDL）
CREATE DATABASE IF NOT EXISTS POC_CM;
CREATE SCHEMA IF NOT EXISTS POC_CM.MFG_CONTEXT_POC;
USE SCHEMA POC_CM.MFG_CONTEXT_POC;

-- 仕入先マスタ（グループ会社フラグ付き）
CREATE OR REPLACE TABLE DIM_SUPPLIER (
    supplier_id        NUMBER,
    supplier_nm        VARCHAR,
    region_cd          VARCHAR,   -- DOMESTIC / OVERSEAS
    group_company_flg  BOOLEAN
);

-- 部品マスタ（購買品/自製、試作品フラグ、安全在庫付き）
CREATE OR REPLACE TABLE DIM_PART (
    part_id           NUMBER,
    part_nm           VARCHAR,
    category_cd       VARCHAR,    -- ELECTRONIC / MECHANICAL / RESIN
    sourcing_cd       VARCHAR,    -- PURCHASED（購買品）/ MADE（自製）
    prototype_flg     BOOLEAN,
    safety_stock_qty  NUMBER
);

-- 製品マスタ
CREATE OR REPLACE TABLE DIM_PRODUCT (
    product_id         VARCHAR,
    product_nm         VARCHAR,
    product_family_cd  VARCHAR,   -- CONTROLLER / SENSOR / MOTOR / GEAR
    prototype_flg      BOOLEAN
);

-- 工場・製造ライン
CREATE OR REPLACE TABLE DIM_PLANT (
    plant_cd  VARCHAR,
    plant_nm  VARCHAR
);
CREATE OR REPLACE TABLE DIM_LINE (
    line_id   VARCHAR,
    line_nm   VARCHAR,
    plant_cd  VARCHAR
);

-- 部品表（製品1台あたりの使用部品と数量）
CREATE OR REPLACE TABLE DIM_BOM (
    product_id    VARCHAR,
    part_id       NUMBER,
    qty_per_unit  NUMBER
);

-- 調達先設定（部品ごとの仕入先と標準リードタイム）
CREATE OR REPLACE TABLE DIM_PART_SOURCE (
    part_id             NUMBER,
    supplier_id         NUMBER,
    std_lead_time_days  NUMBER,
    primary_flg         BOOLEAN
);

-- 発注明細
CREATE OR REPLACE TABLE FCT_PURCHASE_ORDER_LINE (
    po_line_id      NUMBER,
    supplier_id     NUMBER,
    part_id         NUMBER,
    plant_cd        VARCHAR,      -- 納入先工場
    order_date      DATE,
    requested_date  DATE,         -- 希望納期
    promised_date   DATE,         -- 回答納期（仕入先が回答した納期）
    order_qty       NUMBER,
    unit_price_jpy  NUMBER,
    status_cd       VARCHAR       -- OPEN / CLOSED / CANCELLED
);

-- 入荷（検収）。1つの発注明細に複数回入る（分納）
CREATE OR REPLACE TABLE FCT_GOODS_RECEIPT (
    receipt_id    NUMBER,
    po_line_id    NUMBER,
    receipt_date  DATE,
    received_qty  NUMBER,
    accepted_qty  NUMBER,
    rejected_qty  NUMBER
);

-- 月末在庫スナップショット
CREATE OR REPLACE TABLE FCT_INVENTORY_SNAPSHOT (
    snapshot_date  DATE,
    plant_cd       VARCHAR,
    part_id        NUMBER,
    on_hand_qty    NUMBER
);

-- 製造指図
CREATE OR REPLACE TABLE FCT_PRODUCTION_ORDER (
    prod_order_id       NUMBER,
    product_id          VARCHAR,
    plant_cd            VARCHAR,
    line_id             VARCHAR,
    planned_qty         NUMBER,
    planned_start_date  DATE,
    planned_end_date    DATE,
    actual_start_date   DATE,
    actual_end_date     DATE,
    status_cd           VARCHAR   -- PLANNED / IN_PROGRESS / COMPLETED / CANCELLED
);

-- 所要（製造指図ごとの部品の必要数量。BOM展開後。引当済みの発注明細を持つ）
CREATE OR REPLACE TABLE FCT_MATERIAL_REQUIREMENT (
    prod_order_id       NUMBER,
    part_id             NUMBER,
    required_qty        NUMBER,
    required_date       DATE,
    supply_po_line_id   NUMBER    -- 引当した発注明細（自製部品はNULL）
);

-- 製造実績（ライン・日ごと）
CREATE OR REPLACE TABLE FCT_PRODUCTION_RESULT (
    result_id               NUMBER,
    prod_order_id           NUMBER,
    line_id                 VARCHAR,
    result_date             DATE,
    good_qty                NUMBER,   -- 良品数
    scrap_qty               NUMBER,   -- 不良数（廃棄）
    rework_qty              NUMBER,   -- 手直し品の数
    run_minutes             NUMBER,   -- 稼働時間（分）
    planned_down_minutes    NUMBER,   -- 計画停止（分）
    unplanned_down_minutes  NUMBER    -- 計画外停止（分）
);
