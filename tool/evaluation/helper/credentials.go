package main

import (
	"bytes"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"syscall"

	"go.yaml.in/yaml/v3"
	"golang.org/x/sys/unix"
)

const (
	passwordsName = "passwords.yaml"
	dbPassword    = "postgres.password"
	bearerName    = "alertmanager.bearer"
	secretsName   = "secrets.json"
	keyName       = "storage.key"
	queueDigest   = "queue-auth.json"
	queueHeader   = "queue-authorization.header"
	queueActor    = "evaluation-operator"
	queueBearer   = "Authorization: Bearer "
	secretRef     = "evaluation-alertmanager"
	maxImport     = 512 * 1024
	inboxName     = "inbox.password"
	inboxUser     = "evaluation"
)

type passwords struct {
	Development struct {
		Database string `yaml:"database"`
		Service  string `yaml:"serviceSecret"`
	} `yaml:"development"`
}

func secret() string {
	var raw [32]byte
	_, _ = rand.Read(raw[:])
	return base64.RawURLEncoding.EncodeToString(raw[:])
}

func validSecret(value string) bool {
	if len(value) != 43 {
		return false
	}
	data, err := base64.RawURLEncoding.Strict().DecodeString(value)
	if err != nil || len(data) != 32 || base64.RawURLEncoding.EncodeToString(data) != value {
		return false
	}
	// Never accept the repeated-byte keys used in examples and fixtures.
	for _, v := range data[1:] {
		if data[0] != v {
			return true
		}
	}
	return false
}

func safePath(path string, directory bool, mode os.FileMode, uid uint32) error {
	info, err := os.Lstat(path)
	if err != nil {
		return errors.New(filepath.Base(path) + ": missing or unreadable; recover the existing installation files")
	}
	kindOK := info.Mode().IsRegular()
	if directory {
		kindOK = info.IsDir()
	}
	if !kindOK || info.Mode().Perm() != mode || info.Sys().(*syscall.Stat_t).Uid != uid {
		return fmt.Errorf("%s: expected an owner-only file or directory with mode %04o; do not use links", filepath.Base(path), mode)
	}
	return nil
}

func inputUID(root string) (uint32, error) {
	info, err := os.Stat(root)
	if err != nil {
		return 0, errors.New("installation folder is not available")
	}
	return info.Sys().(*syscall.Stat_t).Uid, nil
}

func setupOwner(root string) (uint32, error) {
	uid, err := inputUID(root)
	if err == nil && uid != uint32(os.Geteuid()) {
		return 0, errors.New("setup must run as the owner of the install folder; do not run it with sudo in another user's folder")
	}
	return uid, err
}

func boundedRead(path string, limit int64) ([]byte, error) {
	file, err := os.Open(path)
	if err != nil {
		return nil, fmt.Errorf("%s: missing or unreadable", filepath.Base(path))
	}
	defer file.Close()
	data, err := io.ReadAll(io.LimitReader(file, limit+1))
	if err != nil || int64(len(data)) > limit {
		return nil, fmt.Errorf("%s: unreadable or larger than the input limit", filepath.Base(path))
	}
	return data, nil
}

func readPrivate(dir, name string, uid uint32, limit int64) ([]byte, error) {
	path := filepath.Join(dir, name)
	if err := safePath(path, false, 0600, uid); err != nil {
		return nil, err
	}
	return boundedRead(path, limit)
}

func parseYAML(data []byte, target any, strict bool) bool {
	decoder := yaml.NewDecoder(bytes.NewReader(data))
	decoder.KnownFields(strict)
	if decoder.Decode(target) != nil {
		return false
	}
	var trailing any
	return decoder.Decode(&trailing) == io.EOF
}

// validateCredentials checks every private input that start needs,
// the inbox password included.
func validateCredentials(root string) error {
	if err := validateBase(root); err != nil {
		return err
	}
	uid, err := inputUID(root)
	if err != nil {
		return err
	}
	return validateInbox(filepath.Join(root, ".private"), uid)
}

// validateInbox checks the mail catcher's inbox password. Only setup
// writes it, so every refusal names setup as the remedy.
func validateInbox(dir string, uid uint32) error {
	refused := errors.New(inboxName + ": missing, unreadable or not a real evaluation credential; " +
		"remove it if it exists, then run ./setup to add a new one")
	data, err := readPrivate(dir, inboxName, uid, int64(len(inboxUser)+45))
	if err != nil {
		return refused
	}
	user, password, found := strings.Cut(strings.TrimSuffix(string(data), "\n"), ":")
	if !found || user != inboxUser || !validSecret(password) {
		return refused
	}
	return nil
}

func inboxLine() []byte {
	return []byte(inboxUser + ":" + secret() + "\n")
}

// inboxStep runs at each step of addInbox that a test may interrupt:
// "staged" before the rename and "published" after it. Only tests set it.
var inboxStep = func(string) {}

// addInbox writes a missing inbox password through a temporary file and a
// rename that never replaces an existing file. The caller holds setup's lock.
func addInbox(root string) error {
	dir := filepath.Join(root, ".private")
	uid, err := inputUID(root)
	if err != nil {
		return err
	}
	if _, err := os.Lstat(filepath.Join(dir, inboxName)); !errors.Is(err, os.ErrNotExist) {
		return validateInbox(dir, uid)
	}
	file, err := os.CreateTemp(dir, ".inbox-")
	if err != nil {
		return errors.New("could not stage " + inboxName)
	}
	staged := file.Name()
	defer os.Remove(staged)
	_, writeErr := file.Write(inboxLine())
	syncErr := file.Sync()
	closeErr := file.Close()
	if writeErr != nil || syncErr != nil || closeErr != nil || os.Chmod(staged, 0600) != nil {
		return errors.New("could not stage " + inboxName)
	}
	inboxStep("staged")
	if err := unix.Renameat2(unix.AT_FDCWD, staged, unix.AT_FDCWD, filepath.Join(dir, inboxName), unix.RENAME_NOREPLACE); err != nil {
		return errors.New("could not install " + inboxName + " without replacing an existing file")
	}
	inboxStep("published")
	return nil
}

func validateBase(root string) error {
	if info, err := os.Lstat(filepath.Join(root, "ingest.yaml")); err != nil || !info.Mode().IsRegular() {
		return errors.New("ingest.yaml: missing or not a regular file; recover the existing installation files")
	}
	uid, err := inputUID(root)
	if err != nil {
		return err
	}
	dir := filepath.Join(root, ".private")
	if err := safePath(dir, true, 0700, uid); err != nil {
		return err
	}
	data, err := readPrivate(dir, passwordsName, uid, 4096)
	if err != nil {
		return err
	}
	var configured passwords
	if !parseYAML(data, &configured, true) || !validSecret(configured.Development.Database) || !validSecret(configured.Development.Service) {
		return errors.New("passwords.yaml: development.database and serviceSecret must contain real evaluation credentials")
	}
	password, err := readPrivate(dir, dbPassword, uid, 44)
	if err != nil {
		return err
	}
	if strings.TrimSuffix(string(password), "\n") != configured.Development.Database {
		return errors.New("postgres.password: does not match the database credential in passwords.yaml")
	}
	bearer, err := readPrivate(dir, bearerName, uid, 44)
	if err != nil {
		return err
	}
	token := strings.TrimSuffix(string(bearer), "\n")
	if !validSecret(token) {
		return errors.New("alertmanager.bearer: expected a real evaluation credential")
	}
	key, err := readPrivate(dir, keyName, uid, 44)
	if err != nil {
		return err
	}
	if !validSecret(strings.TrimSuffix(string(key), "\n")) {
		return errors.New("storage.key: expected the private 32-byte evaluation key")
	}
	data, err = readPrivate(dir, secretsName, uid, maxImport)
	if err != nil {
		return err
	}
	var imported map[string]any
	if !json.Valid(data) || !parseYAML(data, &imported, false) || imported[secretRef] != token ||
		!validImport(imported) {
		return errors.New("secrets.json: invalid import or does not match alertmanager.bearer")
	}
	return nil
}

var secretReference = regexp.MustCompile(`^[A-Za-z0-9_.-]{1,128}$`)

func validImport(imported map[string]any) bool {
	if len(imported) > 128 {
		return false
	}
	total := 0
	for ref, value := range imported {
		if !secretReference.MatchString(ref) {
			return false
		}
		switch credential := value.(type) {
		case string:
			if !validSecret(credential) {
				return false
			}
			total += 32
		case map[string]any:
			encoded, ok := credential["bytes"].(string)
			if !ok || len(credential) != 1 || len(encoded) > 21846 {
				return false
			}
			data, err := base64.RawURLEncoding.Strict().DecodeString(encoded)
			if err != nil || len(data) == 0 || len(data) > 16384 ||
				base64.RawURLEncoding.EncodeToString(data) != encoded {
				return false
			}
			total += len(data)
		default:
			return false
		}
	}
	return total <= 256*1024
}

func setupQueueOps(root string) error {
	uid, err := setupOwner(root)
	if err != nil {
		return err
	}
	if err := validateCredentials(root); err != nil {
		return err
	}
	dir := filepath.Join(root, ".private")
	lock, err := os.Open(dir)
	if err != nil {
		return errors.New("could not open the private folder")
	}
	defer lock.Close()
	if err := unix.Flock(int(lock.Fd()), unix.LOCK_EX); err != nil {
		return errors.New("could not lock the private folder")
	}
	_, digestErr := os.Lstat(filepath.Join(dir, queueDigest))
	_, headerErr := os.Lstat(filepath.Join(dir, queueHeader))
	if !errors.Is(digestErr, os.ErrNotExist) || !errors.Is(headerErr, os.ErrNotExist) {
		digest, digestRead := readPrivate(dir, queueDigest, uid, 128)
		header, headerRead := readPrivate(dir, queueHeader, uid, int64(len(queueBearer)+44))
		token, hasBearer := strings.CutPrefix(strings.TrimSuffix(string(header), "\n"), queueBearer)
		var authorized map[string]string
		if digestRead == nil && headerRead == nil && hasBearer && validSecret(token) &&
			json.Unmarshal(digest, &authorized) == nil && len(authorized) == 1 {
			raw, _ := base64.RawURLEncoding.DecodeString(token)
			if authorized[queueActor] == fmt.Sprintf("%x", sha256.Sum256(raw)) {
				return nil
			}
		}
		return errors.New("queue credentials are incomplete, unsafe or do not match; stop Correlia, remove only .private/queue-auth.json and .private/queue-authorization.header, then rerun ./setup queue-ops")
	}
	stage, err := os.MkdirTemp(dir, ".queue-setup-")
	if err != nil {
		return errors.New("could not stage queue credentials")
	}
	defer os.RemoveAll(stage)
	var raw [32]byte
	_, _ = rand.Read(raw[:])
	token := base64.RawURLEncoding.EncodeToString(raw[:])
	digest := fmt.Appendf(nil, "{%q:\"%x\"}\n", queueActor, sha256.Sum256(raw[:]))
	if err := os.WriteFile(filepath.Join(stage, queueDigest), digest, 0600); err != nil {
		return errors.New("could not stage " + queueDigest)
	}
	if err := os.WriteFile(filepath.Join(stage, queueHeader), []byte(queueBearer+token+"\n"), 0600); err != nil {
		return errors.New("could not stage " + queueHeader)
	}
	for _, name := range []string{queueDigest, queueHeader} {
		if err := unix.Renameat2(unix.AT_FDCWD, filepath.Join(stage, name),
			unix.AT_FDCWD, filepath.Join(dir, name), unix.RENAME_NOREPLACE); err != nil {
			return fmt.Errorf("could not install %s without replacing an existing file", name)
		}
	}
	return nil
}

func writeInstall(root string, config []byte, dataExists bool) error {
	if _, err := setupOwner(root); err != nil {
		return err
	}
	lock, err := os.Open(root)
	if err != nil {
		return errors.New("installation folder is not available")
	}
	defer lock.Close()
	if err := unix.Flock(int(lock.Fd()), unix.LOCK_EX); err != nil {
		return errors.New("could not lock the installation folder")
	}
	private := filepath.Join(root, ".private")
	public := filepath.Join(root, "ingest.yaml")
	_, privateErr := os.Lstat(private)
	_, publicErr := os.Lstat(public)
	if !dataExists && errors.Is(privateErr, os.ErrNotExist) && publicErr == nil {
		return errors.New("found ingest.yaml without .private and no data volumes; move ingest.yaml aside, remove any .setup- scratch directories from this installation, and rerun ./setup")
	}
	if !errors.Is(privateErr, os.ErrNotExist) || !errors.Is(publicErr, os.ErrNotExist) {
		// No data volume depends on the inbox password, so setup adds a
		// missing one once every other input is valid (C24).
		if err := validateBase(root); err != nil {
			return err
		}
		return addInbox(root)
	}
	if dataExists {
		return errors.New("existing data volume requires the matching ingest.yaml and .private files; recover them before starting")
	}
	stage, err := os.MkdirTemp(root, ".setup-")
	if err != nil {
		return errors.New("could not stage private setup files")
	}
	defer os.RemoveAll(stage)
	dir := filepath.Join(stage, ".private")
	if err := os.Mkdir(dir, 0700); err != nil {
		return errors.New("could not stage the private folder")
	}
	database, service, bearer, key := secret(), secret(), secret(), secret()
	secrets, _ := json.Marshal(map[string]string{secretRef: bearer})
	for name, data := range map[string][]byte{
		passwordsName: fmt.Appendf(nil, "development:\n  database: %q\n  serviceSecret: %q\n", database, service),
		dbPassword:    []byte(database + "\n"), bearerName: []byte(bearer + "\n"),
		secretsName: secrets, keyName: []byte(key + "\n"), inboxName: inboxLine(),
	} {
		if err := os.WriteFile(filepath.Join(dir, name), data, 0600); err != nil {
			return fmt.Errorf("could not stage %s", name)
		}
	}
	stagedConfig := filepath.Join(stage, "ingest.yaml")
	if err := os.WriteFile(stagedConfig, config, 0644); err != nil {
		return errors.New("could not stage ingest.yaml")
	}
	if err := os.Link(stagedConfig, public); err != nil {
		return errors.New("could not install ingest.yaml without replacing an existing file")
	}
	if err := unix.Renameat2(unix.AT_FDCWD, dir, unix.AT_FDCWD, private, unix.RENAME_NOREPLACE); err != nil {
		return errors.New("could not install .private without replacing existing inputs; inspect ingest.yaml and .private")
	}
	return nil
}
