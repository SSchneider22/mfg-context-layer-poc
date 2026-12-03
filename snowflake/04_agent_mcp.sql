-- Cortex Agent、MCPサーバー、OAuth、権限（業務ルールはAgentにも書かない）
USE ROLE SYSADMIN;
USE SCHEMA POC_CM.MFG_CONTEXT_POC;

CREATE OR REPLACE AGENT AGENT_MFG_ANALYST
  COMMENT = '製造業の部品調達・生産管理・製造データの集計エージェント（業務ルールは持たない）'
  FROM SPECIFICATION
  $$
  orchestration:
    budget:
      seconds: 120
      tokens: 32000
  instructions:
    orchestration: |
      あなたは製造業の部品調達・生産管理・製造データの集計担当です。
      発注・入荷・調達額の集計には AnalystProcurement を、
      製造指図・所要・在庫・製造実績の集計には AnalystProduction を使ってください。
      依頼に含まれる指標名・ディメンション名・絞り込み条件のとおりに集計してください。
      依頼にない条件を、推測で補わないでください。
    response: |
      日本語で回答してください。
      集計結果とあわせて、適用した絞り込み条件を必ず明記してください。
  tools:
    - tool_spec:
        type: "cortex_analyst_text_to_sql"
        name: "AnalystProcurement"
        description: "発注明細・入荷・仕入先・部品のデータ（発注額、検収額、納期の遅延日数、入荷数量、不合格数量）を集計するツール"
    - tool_spec:
        type: "cortex_analyst_text_to_sql"
        name: "AnalystProduction"
        description: "製造指図・所要・在庫・製造実績のデータ（計画数量、良品数、不良数、手直し数、稼働時間、停止時間、在庫数量、所要数量、部品の入荷状況）を集計するツール"
  tool_resources:
    AnalystProcurement:
      semantic_view: "POC_CM.MFG_CONTEXT_POC.SV_PROCUREMENT"
      execution_environment:
        type: "warehouse"
        warehouse: "COMPUTE_WH"
        query_timeout: 60
    AnalystProduction:
      semantic_view: "POC_CM.MFG_CONTEXT_POC.SV_PRODUCTION"
      execution_environment:
        type: "warehouse"
        warehouse: "COMPUTE_WH"
        query_timeout: 60
  $$;

USE ROLE ACCOUNTADMIN;
CREATE ROLE IF NOT EXISTS MFG_MCP_ROLE;

-- OAuth Security Integration（Claudeのカスタムコネクタ用）
CREATE OR REPLACE SECURITY INTEGRATION CLAUDE_MFG_MCP_OAUTH
  TYPE = OAUTH
  OAUTH_CLIENT = CUSTOM
  ENABLED = TRUE
  OAUTH_CLIENT_TYPE = 'CONFIDENTIAL'
  OAUTH_REDIRECT_URI = 'https://claude.ai/api/mcp/auth_callback'
  OAUTH_USE_SECONDARY_ROLES = NONE
  ALLOWED_ROLES_LIST = ('MFG_MCP_ROLE');

-- クライアントIDとシークレットを取得（メモしておく）
SELECT SYSTEM$SHOW_OAUTH_CLIENT_SECRETS('CLAUDE_MFG_MCP_OAUTH');

USE ROLE SYSADMIN;
USE SCHEMA POC_CM.MFG_CONTEXT_POC;

CREATE OR REPLACE MCP SERVER MCP_MFG
  FROM SPECIFICATION
  $$
  tools:
    - name: "mfg-analyst"
      type: "CORTEX_AGENT_RUN"
      identifier: "POC_CM.MFG_CONTEXT_POC.AGENT_MFG_ANALYST"
      title: "Manufacturing Analyst"
      description: "製造業の部品調達・生産管理・製造データ（発注額、検収額、納期の遅延日数、入荷数量、不合格数量、在庫数量、所要数量、製造指図の計画・実績、良品数・不良数・手直し数、稼働・停止時間）を集計するエージェント。指標名・ディメンション名・絞り込み条件を明示して依頼すること。"
      annotations:
        openWorldHint: false
  $$;

-- CREATE OR REPLACE するとMCPサーバーのGRANTが消えるため、作り直したときはここから再実行
USE ROLE ACCOUNTADMIN;
GRANT DATABASE ROLE SNOWFLAKE.CORTEX_AGENT_USER TO ROLE MFG_MCP_ROLE;
GRANT DATABASE ROLE SNOWFLAKE.CORTEX_USER TO ROLE MFG_MCP_ROLE;
GRANT USAGE ON WAREHOUSE COMPUTE_WH TO ROLE MFG_MCP_ROLE;
GRANT USAGE ON DATABASE POC_CM TO ROLE MFG_MCP_ROLE;
GRANT USAGE ON SCHEMA POC_CM.MFG_CONTEXT_POC TO ROLE MFG_MCP_ROLE;
GRANT USAGE ON MCP SERVER POC_CM.MFG_CONTEXT_POC.MCP_MFG TO ROLE MFG_MCP_ROLE;
GRANT USAGE ON AGENT POC_CM.MFG_CONTEXT_POC.AGENT_MFG_ANALYST TO ROLE MFG_MCP_ROLE;
GRANT SELECT, REFERENCES ON SEMANTIC VIEW POC_CM.MFG_CONTEXT_POC.SV_PROCUREMENT TO ROLE MFG_MCP_ROLE;
GRANT SELECT, REFERENCES ON SEMANTIC VIEW POC_CM.MFG_CONTEXT_POC.SV_PRODUCTION TO ROLE MFG_MCP_ROLE;
-- 検証用に、元のテーブルとビューにも参照権限を付与
GRANT SELECT ON ALL TABLES IN SCHEMA POC_CM.MFG_CONTEXT_POC TO ROLE MFG_MCP_ROLE;
GRANT SELECT ON ALL VIEWS IN SCHEMA POC_CM.MFG_CONTEXT_POC TO ROLE MFG_MCP_ROLE;

-- OAuthでサインインするユーザーにロールを付与し、既定のロールとウェアハウスを設定
GRANT ROLE MFG_MCP_ROLE TO USER <ユーザー名>;
ALTER USER <ユーザー名> SET DEFAULT_ROLE = MFG_MCP_ROLE DEFAULT_WAREHOUSE = COMPUTE_WH;

-- MCPサーバーのURL（ホスト名のアンダースコアはハイフンに置き換える）
-- https://<org>-<account>.snowflakecomputing.com/api/v2/databases/POC_CM/schemas/MFG_CONTEXT_POC/mcp-servers/MCP_MFG
