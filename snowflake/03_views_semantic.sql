-- ビューとSemantic View（業務ルールは持たない）
USE SCHEMA POC_CM.MFG_CONTEXT_POC;

-- 発注明細ごとの入荷集計。分納があっても1明細1行
CREATE OR REPLACE VIEW VW_PO_LINE_DELIVERY AS
SELECT
    l.po_line_id, l.supplier_id, l.part_id, l.plant_cd,
    l.requested_date, l.promised_date, l.status_cd,
    l.order_qty, l.unit_price_jpy,
    l.order_qty * l.unit_price_jpy         AS order_amount_jpy,
    MIN(r.receipt_date)                    AS first_receipt_date,
    MAX(r.receipt_date)                    AS last_receipt_date,
    SUM(r.received_qty)                    AS received_qty_total,
    SUM(r.accepted_qty)                    AS accepted_qty_total,
    SUM(r.rejected_qty)                    AS rejected_qty_total,
    SUM(r.accepted_qty) * l.unit_price_jpy AS accepted_amount_jpy
FROM FCT_PURCHASE_ORDER_LINE l
LEFT JOIN FCT_GOODS_RECEIPT r ON r.po_line_id = l.po_line_id
GROUP BY ALL;

-- 製造指図ごとの実績集計。1指図1行
CREATE OR REPLACE VIEW VW_PRODUCTION_ORDER_PROGRESS AS
SELECT
    o.prod_order_id, o.product_id, o.plant_cd, o.line_id,
    o.planned_qty, o.planned_start_date, o.planned_end_date,
    o.actual_start_date, o.actual_end_date, o.status_cd,
    COALESCE(SUM(r.good_qty), 0)   AS good_qty_total,
    COALESCE(SUM(r.scrap_qty), 0)  AS scrap_qty_total,
    COALESCE(SUM(r.rework_qty), 0) AS rework_qty_total
FROM FCT_PRODUCTION_ORDER o
LEFT JOIN FCT_PRODUCTION_RESULT r ON r.prod_order_id = o.prod_order_id
GROUP BY ALL;

-- 所要と、引当した発注明細の入荷状況を並べたビュー（事実のみ。遅れの判断は含まない）
CREATE OR REPLACE VIEW VW_MATERIAL_SUPPLY AS
SELECT
    m.prod_order_id, m.part_id, m.required_qty, m.required_date,
    m.supply_po_line_id,
    d.status_cd           AS supply_status_cd,
    d.promised_date       AS supply_promised_date,
    d.last_receipt_date   AS supply_last_receipt_date
FROM FCT_MATERIAL_REQUIREMENT m
LEFT JOIN VW_PO_LINE_DELIVERY d ON d.po_line_id = m.supply_po_line_id;

-- 調達系のSemantic View
CREATE OR REPLACE SEMANTIC VIEW SV_PROCUREMENT
  TABLES (
    po_line  AS POC_CM.MFG_CONTEXT_POC.VW_PO_LINE_DELIVERY
      PRIMARY KEY (po_line_id)
      COMMENT = '発注明細ごとの入荷集計。1行が1発注明細',
    supplier AS POC_CM.MFG_CONTEXT_POC.DIM_SUPPLIER
      PRIMARY KEY (supplier_id)
      COMMENT = '仕入先マスタ',
    part     AS POC_CM.MFG_CONTEXT_POC.DIM_PART
      PRIMARY KEY (part_id)
      COMMENT = '部品マスタ'
  )
  RELATIONSHIPS (
    po_line_to_supplier AS po_line (supplier_id) REFERENCES supplier,
    po_line_to_part     AS po_line (part_id) REFERENCES part
  )
  DIMENSIONS (
    po_line.plant_code AS po_line.plant_cd
      COMMENT = '納入先工場コード: P01, P02, P03',
    po_line.order_status AS po_line.status_cd
      COMMENT = '発注明細の状態: OPEN（入荷未完了）, CLOSED（入荷完了）, CANCELLED（キャンセル）',
    po_line.due_month AS TO_CHAR(po_line.promised_date, 'YYYY-MM')
      COMMENT = '回答納期の年月（YYYY-MM）',
    po_line.delay_days_vs_promised AS DATEDIFF('day', po_line.promised_date, po_line.last_receipt_date)
      COMMENT = '最終入荷日 − 回答納期（日）。分納は最終入荷日で算出。マイナスは早着。入荷がない明細はNULL',
    po_line.delay_days_vs_requested AS DATEDIFF('day', po_line.requested_date, po_line.last_receipt_date)
      COMMENT = '最終入荷日 − 希望納期（日）。分納は最終入荷日で算出。マイナスは早着。入荷がない明細はNULL',
    supplier.supplier_name AS supplier.supplier_nm
      COMMENT = '仕入先名',
    supplier.supplier_region AS supplier.region_cd
      COMMENT = '仕入先の地域: DOMESTIC（国内）, OVERSEAS（海外）',
    supplier.is_group_company AS supplier.group_company_flg
      COMMENT = 'グループ会社の仕入先か',
    part.part_name AS part.part_nm
      COMMENT = '部品名',
    part.part_category AS part.category_cd
      COMMENT = '部品区分: ELECTRONIC, MECHANICAL, RESIN',
    part.part_sourcing AS part.sourcing_cd
      COMMENT = '調達区分: PURCHASED（購買品）, MADE（自製）',
    part.is_prototype AS part.prototype_flg
      COMMENT = '試作品か'
  )
  METRICS (
    po_line.po_line_count AS COUNT(po_line.po_line_id)
      COMMENT = '発注明細の件数',
    po_line.total_order_amount_jpy AS SUM(po_line.order_amount_jpy)
      COMMENT = '発注金額の合計（円）。発注数量 × 単価',
    po_line.total_accepted_amount_jpy AS SUM(po_line.accepted_amount_jpy)
      COMMENT = '検収金額の合計（円）。合格数量 × 単価',
    po_line.total_received_qty AS SUM(po_line.received_qty_total)
      COMMENT = '入荷数量の合計',
    po_line.total_rejected_qty AS SUM(po_line.rejected_qty_total)
      COMMENT = '不合格数量の合計'
  )
  COMMENT = '部品調達の発注・入荷に関するSemantic View（業務ルールは含まない）';

-- 生産管理・製造系のSemantic View
CREATE OR REPLACE SEMANTIC VIEW SV_PRODUCTION
  TABLES (
    prod_order AS POC_CM.MFG_CONTEXT_POC.VW_PRODUCTION_ORDER_PROGRESS
      PRIMARY KEY (prod_order_id)
      COMMENT = '製造指図ごとの実績集計。1行が1製造指図',
    result     AS POC_CM.MFG_CONTEXT_POC.FCT_PRODUCTION_RESULT
      PRIMARY KEY (result_id)
      COMMENT = '製造実績。ライン・日ごとの1行',
    material   AS POC_CM.MFG_CONTEXT_POC.VW_MATERIAL_SUPPLY
      PRIMARY KEY (prod_order_id, part_id)
      COMMENT = '製造指図ごとの部品の所要と、引当した発注明細の入荷状況',
    inventory  AS POC_CM.MFG_CONTEXT_POC.FCT_INVENTORY_SNAPSHOT
      PRIMARY KEY (snapshot_date, plant_cd, part_id)
      COMMENT = '月末在庫スナップショット',
    product    AS POC_CM.MFG_CONTEXT_POC.DIM_PRODUCT
      PRIMARY KEY (product_id)
      COMMENT = '製品マスタ',
    part       AS POC_CM.MFG_CONTEXT_POC.DIM_PART
      PRIMARY KEY (part_id)
      COMMENT = '部品マスタ',
    plant      AS POC_CM.MFG_CONTEXT_POC.DIM_PLANT
      PRIMARY KEY (plant_cd)
      COMMENT = '工場マスタ',
    line       AS POC_CM.MFG_CONTEXT_POC.DIM_LINE
      PRIMARY KEY (line_id)
      COMMENT = '製造ラインマスタ'
  )
  RELATIONSHIPS (
    order_to_product   AS prod_order (product_id) REFERENCES product,
    order_to_plant     AS prod_order (plant_cd) REFERENCES plant,
    order_to_line      AS prod_order (line_id) REFERENCES line,
    result_to_order    AS result (prod_order_id) REFERENCES prod_order,
    result_to_line     AS result (line_id) REFERENCES line,
    material_to_order  AS material (prod_order_id) REFERENCES prod_order,
    material_to_part   AS material (part_id) REFERENCES part,
    inventory_to_part  AS inventory (part_id) REFERENCES part,
    inventory_to_plant AS inventory (plant_cd) REFERENCES plant
  )
  DIMENSIONS (
    prod_order.order_status AS prod_order.status_cd
      COMMENT = '製造指図の状態: PLANNED（未着手）, IN_PROGRESS（仕掛中）, COMPLETED（完了）, CANCELLED（キャンセル）',
    prod_order.planned_start_month AS TO_CHAR(prod_order.planned_start_date, 'YYYY-MM')
      COMMENT = '計画開始日の年月（YYYY-MM）',
    prod_order.planned_end_month AS TO_CHAR(prod_order.planned_end_date, 'YYYY-MM')
      COMMENT = '計画完了日の年月（YYYY-MM）',
    prod_order.start_delay_days AS DATEDIFF('day', prod_order.planned_start_date, prod_order.actual_start_date)
      COMMENT = '実績開始日 − 計画開始日（日）。未着手はNULL',
    prod_order.end_delay_days AS DATEDIFF('day', prod_order.planned_end_date, prod_order.actual_end_date)
      COMMENT = '実績完了日 − 計画完了日（日）。未完了はNULL',
    product.product_name AS product.product_nm
      COMMENT = '製品名',
    product.product_family AS product.product_family_cd
      COMMENT = '製品群: CONTROLLER, SENSOR, MOTOR, GEAR',
    product.is_prototype_product AS product.prototype_flg
      COMMENT = '試作品の製品か',
    plant.plant_name AS plant.plant_nm
      COMMENT = '工場名',
    line.line_name AS line.line_nm
      COMMENT = '製造ライン名',
    result.result_month AS TO_CHAR(result.result_date, 'YYYY-MM')
      COMMENT = '製造実績日の年月（YYYY-MM）',
    material.required_month AS TO_CHAR(material.required_date, 'YYYY-MM')
      COMMENT = '所要日の年月（YYYY-MM）',
    material.supply_late_days AS DATEDIFF('day', material.required_date, material.supply_last_receipt_date)
      COMMENT = '引当した発注明細の最終入荷日 − 所要日（日）。プラスは所要日より後に入荷。自製部品・未入荷はNULL',
    material.supply_status AS material.supply_status_cd
      COMMENT = '引当した発注明細の状態: OPEN, CLOSED, CANCELLED。自製部品はNULL',
    inventory.snapshot_date AS inventory.snapshot_date
      COMMENT = '在庫スナップショットの基準日（月末）',
    part.part_name AS part.part_nm
      COMMENT = '部品名',
    part.part_sourcing AS part.sourcing_cd
      COMMENT = '調達区分: PURCHASED（購買品）, MADE（自製）',
    part.is_prototype AS part.prototype_flg
      COMMENT = '試作品の部品か',
    part.safety_stock_qty AS part.safety_stock_qty
      COMMENT = '安全在庫数量'
  )
  METRICS (
    prod_order.prod_order_count AS COUNT(prod_order.prod_order_id)
      COMMENT = '製造指図の件数',
    prod_order.total_planned_qty AS SUM(prod_order.planned_qty)
      COMMENT = '計画数量の合計',
    prod_order.total_good_qty AS SUM(prod_order.good_qty_total)
      COMMENT = '指図ごとの良品数の合計',
    result.sum_good_qty AS SUM(result.good_qty)
      COMMENT = '良品数の合計',
    result.sum_scrap_qty AS SUM(result.scrap_qty)
      COMMENT = '不良数（廃棄）の合計',
    result.sum_rework_qty AS SUM(result.rework_qty)
      COMMENT = '手直し品の数の合計',
    result.sum_run_minutes AS SUM(result.run_minutes)
      COMMENT = '稼働時間の合計（分）',
    result.sum_planned_down_minutes AS SUM(result.planned_down_minutes)
      COMMENT = '計画停止時間の合計（分）',
    result.sum_unplanned_down_minutes AS SUM(result.unplanned_down_minutes)
      COMMENT = '計画外停止時間の合計（分）',
    material.total_required_qty AS SUM(material.required_qty)
      COMMENT = '所要数量の合計',
    material.material_order_count AS COUNT(DISTINCT material.prod_order_id)
      COMMENT = '所要を持つ製造指図の件数（重複なし）',
    inventory.total_on_hand_qty AS SUM(inventory.on_hand_qty)
      COMMENT = '在庫数量の合計'
  )
  COMMENT = '生産管理・製造に関するSemantic View（業務ルールは含まない）';
