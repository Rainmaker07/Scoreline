CREATE TABLE IF NOT EXISTS devices (token TEXT PRIMARY KEY, env TEXT NOT NULL, updated INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS subs (
  token TEXT NOT NULL, kind TEXT NOT NULL, league TEXT NOT NULL, entity TEXT NOT NULL,
  name TEXT, espn TEXT NOT NULL, prefs TEXT NOT NULL,
  PRIMARY KEY (token, kind, league, entity)
);
CREATE INDEX IF NOT EXISTS subs_espn ON subs (espn);
CREATE TABLE IF NOT EXISTS activities (
  push_token TEXT PRIMARY KEY, game_id TEXT NOT NULL, league TEXT NOT NULL, espn TEXT NOT NULL,
  env TEXT NOT NULL, created INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS activities_game ON activities (espn, game_id);
CREATE TABLE IF NOT EXISTS games (id TEXT PRIMARY KEY, sig TEXT NOT NULL, updated INTEGER NOT NULL);
