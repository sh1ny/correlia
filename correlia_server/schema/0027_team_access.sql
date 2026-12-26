-- Teams start empty, and every incident stays without a team (ADR 0055).
-- Correlia has no call, rule or setting that adds a team yet. Do not add one by hand.
CREATE TABLE team (
  key text PRIMARY KEY,
  name text NOT NULL
);

CREATE TABLE team_member (
  person_id uuid REFERENCES person(id),
  team_id text REFERENCES team(key),
  role text NOT NULL CHECK (role IN ('viewer','operator')),
  PRIMARY KEY (person_id,team_id)
);

-- Only a split copies the team of an incident. Nothing changes it later.
ALTER TABLE incidents ADD COLUMN team_id text REFERENCES team(key);
