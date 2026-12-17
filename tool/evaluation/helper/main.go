package main

import (
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
)

const pluginPath = "/opt/correlia/plugins/output-nats"

func pluginDigest() (string, error) {
	file, err := os.Open(pluginPath)
	if err != nil {
		return "", err
	}
	defer file.Close()
	hash := sha256.New()
	if _, err := io.Copy(hash, file); err != nil {
		return "", err
	}
	return fmt.Sprintf("%x", hash.Sum(nil)), nil
}

func main() {
	if err := command(os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func command(args []string) error {
	switch {
	case len(args) == 1 && args[0] == "plugin-digest":
		digest, err := pluginDigest()
		if err != nil {
			return errors.New("could not read the bundled output-nats executable")
		}
		fmt.Println(digest)
		return nil
	case len(args) == 3 && args[0] == "setup":
		if args[2] != "existing-data" && args[2] != "new-install" {
			return errors.New("setup requires the installation data status")
		}
		receipt, err := boundedRead("/opt/correlia/evaluation-inputs/output-nats.sha256", 65)
		if err != nil {
			return err
		}
		digest := strings.TrimSpace(string(receipt))
		template, err := boundedRead("/opt/correlia/evaluation-inputs/ingest.yaml", 128*1024)
		if err != nil {
			return err
		}
		config := strings.ReplaceAll(string(template), "@PLUGIN_SHA256@", digest)
		return writeInstall(args[1], []byte(config), args[2] == "existing-data")
	case len(args) == 2 && args[0] == "queue-ops":
		return setupQueueOps(args[1])
	case len(args) == 2 && args[0] == "upgrade-inputs":
		return upgradeInputs(args[1])
	case len(args) == 1 && args[0] == "volume-names":
		return volumeNames(os.Stdin)
	case len(args) == 1 && args[0] == "stream-init":
		return setupStream()
	case len(args) == 1 && args[0] == "inside-relay":
		return relay(true)
	case len(args) == 1 && args[0] == "host-relay":
		return relay(false)
	case len(args) == 1 && args[0] == "healthy":
		return healthy(false)
	case len(args) == 1 && args[0] == "healthy-sockets":
		return healthy(true)
	case len(args) == 2 && args[0] == "preflight":
		if err := matchProject(os.Getenv("CORRELIA_EVAL_EXPECTED_PROJECT"), os.Getenv("CORRELIA_EVAL_PROJECT")); err != nil {
			return err
		}
		return preflight(args[1])
	case len(args) == 3 && args[0] == "stage":
		if err := preflight(args[1]); err != nil {
			return err
		}
		return stageInputs(args[1], args[2])
	default:
		return errors.New("unknown evaluation command")
	}
}

func volumeNames(input io.Reader) error {
	var config struct {
		Name     string
		Services map[string]struct{ Environment map[string]string }
		Volumes  map[string]struct{ Name string }
	}
	if err := json.NewDecoder(input).Decode(&config); err != nil || config.Name == "" {
		return errors.New("could not read the evaluation Compose project")
	}
	if err := matchProject(config.Services["preflight"].Environment["CORRELIA_EVAL_EXPECTED_PROJECT"], config.Name); err != nil {
		return err
	}
	for _, volume := range []string{"postgres-data", "nats-data"} {
		name := config.Name + "_" + volume
		if config.Volumes[volume].Name != name {
			return fmt.Errorf("Compose volume %s does not match the project", volume)
		}
		fmt.Println(name)
	}
	return nil
}

func matchProject(expected, actual string) error {
	if expected == "" || expected != actual {
		return errors.New("use the bundle project without COMPOSE_PROJECT_NAME or -p overrides")
	}
	return nil
}

func preflight(root string) error {
	if err := validateCredentials(root); err != nil {
		return err
	}
	cfg, err := boundedRead(filepath.Join(root, "ingest.yaml"), 1024*1024)
	if err != nil {
		return err
	}
	var input struct {
		Outputs []struct {
			Kind   string `yaml:"kind"`
			Plugin string `yaml:"plugin"`
			SHA256 string `yaml:"sha256"`
		} `yaml:"outputs"`
	}
	if !parseYAML(cfg, &input, false) {
		return errors.New("ingest.yaml: invalid evaluation config")
	}
	digest, err := pluginDigest()
	if err != nil {
		return errors.New("could not read the bundled output-nats executable")
	}
	for _, output := range input.Outputs {
		if output.Kind == "plugin" && (output.Plugin != "output-nats" || output.SHA256 != digest) {
			return errors.New("ingest.yaml: plugin pin does not match the bundled output-nats executable")
		}
	}
	return nil
}

func upgradeInputs(root string) error {
	data, err := boundedRead(filepath.Join(root, "ingest.yaml"), 1024*1024)
	if err != nil {
		return err
	}
	var info struct {
		Revision int64  `yaml:"revision"`
		Expected string `yaml:"expected_active_snapshot"`
	}
	if !parseYAML(data, &info, false) || info.Revision <= 0 ||
		(info.Expected != "" && (len(info.Expected) != 64 || strings.IndexFunc(info.Expected, func(r rune) bool {
			return !strings.ContainsRune("0123456789abcdef", r)
		}) >= 0)) {
		return errors.New("ingest.yaml: invalid revision or expected active snapshot")
	}
	digest, err := pluginDigest()
	if err != nil {
		return errors.New("could not read the bundled output-nats executable")
	}
	fmt.Printf("%s %d %s\n", digest, info.Revision, info.Expected)
	return nil
}

func stageInputs(root, dest string) error {
	names := []string{passwordsName, secretsName, keyName}
	if os.Getenv("CORRELIA_DEAD_LETTER_CREDENTIALS_FILE") == filepath.Join(dest, queueDigest) {
		uid, err := inputUID(root)
		if err != nil {
			return err
		}
		if err := safePath(filepath.Join(root, ".private", queueDigest), false, 0600, uid); err != nil {
			return err
		}
		names = append(names, queueDigest)
	}
	for _, name := range names {
		data, err := boundedRead(filepath.Join(root, ".private", name), maxImport)
		if err != nil {
			return err
		}
		if err := os.WriteFile(filepath.Join(dest, name), data, 0600); err != nil {
			return fmt.Errorf("could not stage %s", name)
		}
	}
	return nil
}
