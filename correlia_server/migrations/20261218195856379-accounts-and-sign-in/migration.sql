BEGIN;

--
-- ACTION CREATE TABLE
--
CREATE TABLE "access_budget" (
    "id" bigserial PRIMARY KEY,
    "name" text NOT NULL,
    "windowStart" timestamp without time zone NOT NULL,
    "used" bigint NOT NULL
);

-- Indexes
CREATE UNIQUE INDEX "access_budget_name_idx" ON "access_budget" USING btree ("name");

--
-- ACTION CREATE TABLE
--
CREATE TABLE "access_event" (
    "id" bigserial PRIMARY KEY,
    "occurredAt" timestamp without time zone NOT NULL,
    "kind" text NOT NULL,
    "actorRef" text NOT NULL,
    "subjectPersonId" bigint,
    "subjectSessionId" bigint,
    "eventCount" bigint NOT NULL,
    "detail" text
);

-- Indexes
CREATE INDEX "access_event_subject_idx" ON "access_event" USING btree ("subjectPersonId", "occurredAt");

--
-- ACTION CREATE TABLE
--
CREATE TABLE "access_key_check" (
    "id" bigserial PRIMARY KEY,
    "slot" bigint NOT NULL,
    "checkHmac" bytea NOT NULL,
    "rotation" bigint NOT NULL,
    "consoleOrigin" text NOT NULL,
    "installationId" text NOT NULL
);

-- Indexes
CREATE UNIQUE INDEX "access_key_check_slot_idx" ON "access_key_check" USING btree ("slot");

--
-- ACTION CREATE TABLE
--
CREATE TABLE "first_admin" (
    "id" bigserial PRIMARY KEY,
    "slot" bigint NOT NULL,
    "tokenDigest" bytea,
    "generation" bigint NOT NULL,
    "tokenRotation" bigint NOT NULL,
    "tokenWriterId" bytea,
    "claimId" bigint,
    "claimChallenge" bigint NOT NULL,
    "claimEmail" text,
    "claimHmac" bytea,
    "claimExpiresAt" timestamp without time zone,
    "claimWrongTries" bigint NOT NULL,
    "claimLastAt" timestamp without time zone,
    "claimHourCount" bigint NOT NULL,
    "claimHourStart" timestamp without time zone
);

-- Indexes
CREATE UNIQUE INDEX "first_admin_slot_idx" ON "first_admin" USING btree ("slot");

--
-- ACTION CREATE TABLE
--
CREATE TABLE "person" (
    "id" bigserial PRIMARY KEY,
    "email" text NOT NULL,
    "emailKey" text,
    "emailSort" bytea NOT NULL,
    "displayName" text,
    "nameSort" bytea NOT NULL,
    "role" text NOT NULL,
    "state" text NOT NULL,
    "invitedAt" timestamp without time zone NOT NULL,
    "lastSignInAt" timestamp without time zone,
    "codeChallenge" bigint NOT NULL,
    "codeLastAt" timestamp without time zone,
    "codeHourCount" bigint NOT NULL,
    "codeHourStart" timestamp without time zone
);

-- Indexes
CREATE UNIQUE INDEX "person_email_key_idx" ON "person" USING btree ("emailKey");
CREATE INDEX "person_email_sort_idx" ON "person" USING btree ("emailSort", "id");
CREATE INDEX "person_name_sort_idx" ON "person" USING btree ("nameSort", "id");
CREATE INDEX "person_state_idx" ON "person" USING btree ("state", "id");
CREATE INDEX "person_role_state_idx" ON "person" USING btree ("role", "state");

--
-- ACTION CREATE TABLE
--
CREATE TABLE "person_session" (
    "id" bigserial PRIMARY KEY,
    "personId" bigint NOT NULL,
    "tokenDigest" bytea NOT NULL,
    "handle" bytea NOT NULL,
    "createdAt" timestamp without time zone NOT NULL,
    "lastUsedAt" timestamp without time zone NOT NULL,
    "endedAt" timestamp without time zone,
    "endReason" text,
    "browser" text NOT NULL
);

-- Indexes
CREATE UNIQUE INDEX "person_session_token_idx" ON "person_session" USING btree ("tokenDigest");
CREATE UNIQUE INDEX "person_session_handle_idx" ON "person_session" USING btree ("handle");
CREATE INDEX "person_session_person_idx" ON "person_session" USING btree ("personId", "endedAt");
CREATE INDEX "person_session_idle_idx" ON "person_session" USING btree ("endedAt", "lastUsedAt");
CREATE INDEX "person_session_absolute_idx" ON "person_session" USING btree ("endedAt", "createdAt");
CREATE INDEX "person_session_ended_idx" ON "person_session" USING btree ("endedAt");

--
-- ACTION CREATE TABLE
--
CREATE TABLE "sign_in_code" (
    "id" bigserial PRIMARY KEY,
    "personId" bigint NOT NULL,
    "challenge" bigint NOT NULL,
    "codeHmac" bytea NOT NULL,
    "expiresAt" timestamp without time zone NOT NULL,
    "wrongTries" bigint NOT NULL
);

-- Indexes
CREATE UNIQUE INDEX "sign_in_code_person_idx" ON "sign_in_code" USING btree ("personId");
CREATE INDEX "sign_in_code_expiry_idx" ON "sign_in_code" USING btree ("expiresAt");

--
-- ACTION CREATE FOREIGN KEY
--
ALTER TABLE ONLY "person_session"
    ADD CONSTRAINT "person_session_fk_0"
    FOREIGN KEY("personId")
    REFERENCES "person"("id")
    ON DELETE RESTRICT
    ON UPDATE NO ACTION;

--
-- ACTION CREATE FOREIGN KEY
--
ALTER TABLE ONLY "sign_in_code"
    ADD CONSTRAINT "sign_in_code_fk_0"
    FOREIGN KEY("personId")
    REFERENCES "person"("id")
    ON DELETE RESTRICT
    ON UPDATE NO ACTION;


--
-- MIGRATION VERSION FOR correlia
--
INSERT INTO "serverpod_migrations" ("module", "version", "timestamp")
    VALUES ('correlia', '20261218195856379-accounts-and-sign-in', now())
    ON CONFLICT ("module")
    DO UPDATE SET "version" = '20261218195856379-accounts-and-sign-in', "timestamp" = now();

--
-- MIGRATION VERSION FOR serverpod
--
INSERT INTO "serverpod_migrations" ("module", "version", "timestamp")
    VALUES ('serverpod', '20260824182259319', now())
    ON CONFLICT ("module")
    DO UPDATE SET "version" = '20260824182259319', "timestamp" = now();


COMMIT;
