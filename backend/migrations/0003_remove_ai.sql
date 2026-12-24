-- The AI features (briefing summaries, Claude proxy) were removed; drop their usage counter.
--   npm run migrate:0003:remote
DROP TABLE IF EXISTS ai_usage;
