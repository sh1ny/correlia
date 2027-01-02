-- The saved incident views of each person. They start empty.
-- People stay when their access ends, so the removal deletes their views itself.
CREATE TABLE incident_view (
  person_id uuid REFERENCES person(id),
  id uuid DEFAULT gen_random_uuid(),
  name text NOT NULL,
  description text NOT NULL,
  PRIMARY KEY (person_id,id)
);
