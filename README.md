# mfg-context-layer-poc

製造業（部品調達・生産管理・製造）のコンテキストレイヤー検証用ファイル一式です。

Googleドライブ上に置いたコンテキストレイヤー（catalog / 用語集 / オントロジー）を、Claudeから必ず参照させたうえでSnowflakeを分析する構成を検証するためのファイルです。

検証の手順と結果は、次の記事にまとめています。

https://dev.classmethod.jp/articles/query-with-context-layer-and-snowflake-cortex-agent-for-manufacturing/

## 構成

```
context-layer-poc/
├── ContextLayer/                      ← Googleドライブにそのままアップロードするフォルダ
│   ├── index.md                       ← AI用索引（用語 → 参照先）
│   ├── 01_catalog/                    ← tables.csv, columns.csv（Semantic Viewの指標名・切り口名との対応つき）
│   ├── 02_glossary/glossary.csv       ← 用語・同義語・確認項目・既定値（KPI定義を含む）
│   └── 05_ontology/
│       ├── 00_Core/core.oont.yaml                    ← 取引先・仕入先・部品・製品・工場・製造ライン・調達先設定・部品表
│       ├── 10_Procurement/procurement.oont.yaml      ← 発注・入荷（納期遵守率・調達額・受入不良率）
│       ├── 20_Inventory/inventory.oont.yaml          ← 月末在庫（在庫日数・安全在庫割れ部品）
│       ├── 30_Production/production.oont.yaml        ← 製造指図・所要（製造計画達成率・部品起因の着手遅れ）
│       └── 40_Manufacturing/manufacturing.oont.yaml  ← 製造実績（歩留まり・ライン稼働率）
├── snowflake/                         ← Snowflake側の一式（POC_CM.MFG_CONTEXT_POC）
│   ├── 01_ddl.sql                     ← テーブル13個
│   ├── 02_seed.sql                    ← サンプルデータ
│   ├── 03_views_semantic.sql          ← ビュー3個とSemantic View（SV_PROCUREMENT / SV_PRODUCTION）
│   └── 04_agent_mcp.sql               ← Cortex Agent、MCPサーバー、OAuth、権限
└── skill/
    └── manufacturing-context-analyst/SKILL.md   ← Googleドライブ参照の手順を定めるSkill（zipも同梱）
```

## 概念のつながり（ontology）

```
仕入先 ─(調達先設定)─ 部品 ─(部品表明細)─ 製品
                       │                  │
              発注明細 → 所要 → 製造指図 ← 製造実績
                       （引当）   │
                              工場・製造ライン
```

発注明細と所要は、所要の `supply_po_line_id`（引当した発注明細ID）で対応付けます（部品IDだけでは結合しません）。所要から製造指図 → 製品、部品へと辿ることで、「部品の入荷遅れで着手が遅れうる製造指図」のような、調達・生産管理・製造をまたぐ問いに答えられます。

## ontology ファイルについて

- 拡張子は `*.oont.yaml`（Ontology Viewer 拡張機能が認識する形式）です
- 形式は拡張機能の JSON Schema（`schemas/object-ontology.schema.json`）で検証済みです
- 拡張機能は複数ファイルにまたがる参照に対応していないため、**各ファイルは単体で完結**させています。領域ファイルでは、Coreの部品・製品などを ID 項目と `description` で参照先を示しています
- KPI定義は `KpiDefinition` オブジェクトの `objects`（インスタンス）として持たせています（確認項目・既定値・分子/分母・必須条件・Semantic Viewの名前）
- `glossary.csv` の `term_id` と `KpiDefinition.glossaryTermId` が対応します
- catalog の `ontology_ref`（例: `Core.Part.partId`）は、ontologyの「領域.概念.プロパティ」を指します

## セットアップ

1. Snowflake で `snowflake/01_ddl.sql` → `02_seed.sql` → `03_views_semantic.sql` → `04_agent_mcp.sql` の順に実行する（`<ユーザー名>` は置き換える）
2. `ContextLayer/` フォルダを Googleドライブのマイドライブ直下にアップロードする（フォルダ名は変えない）
3. `skill/manufacturing-context-analyst.zip` を、Claude の Skill としてアップロードする
4. Claude に Googleドライブのコネクタと、Snowflake のカスタムコネクタ（MCPサーバー `MCP_MFG`）を接続する

## 検証の質問（12問）と期待値（2026年10月）

質問と期待値は、上記の記事の「試してみた」にあります。期待値は、サンプルデータからSQLで集計した値を、別途Pythonでも検算しています。

## 検証の範囲と制限

- Skillはモデルへの手順の指示で、Snowflakeのツール呼び出しを技術的に遮断するものではありません。12問の質問セットでは、Snowflakeに問い合わせる前にGoogleドライブを参照する動作を確認しています
- 領域間の参照はID項目と `description` で表現しており、Claudeが複数ファイルを読み合わせて解釈します。ファイルをまたぐ参照整合性の検証や、統合したグラフとしての探索は行っていません
- Object Ontology形式は拡張機能独自のもので、W3CのOWLなどの標準形式ではありません。Ontology Viewerでは、図として表示できることを確認しています（定義の業務上の妥当性の確認ではありません）
- Semantic Viewには部品表（`DIM_BOM`）を含めていません。製品を構成する部品は、製造指図の所要に現れる部品で代用しています
- `部品起因の着手遅れ` は、引当した発注明細の最終入荷日が所要日より後の製造指図を抽出する定義です。実際に着手が遅れたか、原因が部品かどうかは判定していません

## 注意

- サンプルデータはすべて架空のものです
- `<ユーザー名>`、`<org>-<account>` は、利用する環境の値に置き換えてください
- OAuthのクライアントIDとシークレットは、このリポジトリに含めません。Snowflakeで発行したものを、Claudeのカスタムコネクタの設定画面に直接入力してください

## ライセンス

MIT
