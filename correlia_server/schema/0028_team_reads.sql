-- The exact stored team key of an alert (ADR 0057). Old alerts keep null, and
-- nothing writes a key yet.
ALTER TABLE alerts ADD COLUMN team_id text;

-- Alert reads find the firing alerts before their incidents. This build blocks
-- readers and writers of alerts, so stop every Correlia process first.
CREATE INDEX alerts_firing_id_idx ON alerts (id) WHERE status = 'firing';
