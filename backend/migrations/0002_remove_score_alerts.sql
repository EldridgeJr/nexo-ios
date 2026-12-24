-- The "Chancen Score" alert type was removed: the backend never evaluated it, so these
-- alerts could never fire. Run once: npm run migrate:0002:remote
-- (The CHECK constraint still allows 'score'; the API rejects it and hides any leftovers.)

DELETE FROM alerts WHERE type = 'score';
