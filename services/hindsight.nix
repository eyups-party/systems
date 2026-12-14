{
  config,
  lib,
  pkgs,
  vars,
  ...
}:

# Hindsight memory API for OMP, loopback only without an API key, and its
# control panel for the LAN and NetBird.

let
  # The slim server lacks the in-process ONNX embedding dependencies.
  hindsight = pkgs.hindsight-api-slim.overridePythonAttrs (old: {
    dependencies =
      old.dependencies
      ++ (with pkgs.python3Packages; [
        onnxruntime
        transformers
      ]);
  });

  # Pinned, so the service needs no network at runtime.
  model =
    let
      rev = "614241f622f53c4eeff9890bdc4f31cfecc418b3";
    in
    pkgs.linkFarm "multilingual-e5-small-onnx" (
      lib.mapAttrs
        (
          name: hash:
          pkgs.fetchurl {
            url = "https://huggingface.co/intfloat/multilingual-e5-small/resolve/${rev}/onnx/${name}";
            inherit hash;
          }
        )
        {
          "model.onnx" = "sha256-ykVsBrOpUF3f2RMUCJFt15KQNoMx59drtiHxy6a8hmU=";
          "config.json" = "sha256-u7fBMz/Es+J/vJzV0gcKq8wdTfuZkXw2M+dy+XVFprY=";
          "special_tokens_map.json" = "sha256-0FSX8dpSxeCVVMDNh0A3oIPh3Buc/UgDTRxxfxr8B6c=";
          "tokenizer.json" = "sha256-C0Sp17UcPGJiZkDNoOLC9w/azcJbu9aAODadFOvfTDk=";
          "tokenizer_config.json" = "sha256-oda8hzSm9jXcFYUIvvAA+OLlp1nH2S+YSyyG5f9TQls=";
        }
    );

  # OMP's transcript retention does not redact. Blocking would reject the whole
  # session document on every later retain once a secret appears in it.
  bankTemplate = builtins.toJSON {
    version = "1";
    bank.memory_defense = {
      enabled = true;
      rules = [
        {
          on = "sensitive_data";
          action = "redact";
          exclude = [
            "credit_card"
            "ssn_us"
          ];
        }
      ];
    };
  };

  # Not ensureDatabases/ensureUsers: those restart everything behind postgresql.target.
  # Only pgvector needs a superuser.
  databaseSetup = pkgs.writeText "hindsight-setup.sql" ''
    SELECT 'CREATE ROLE hindsight LOGIN'
      WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'hindsight') \gexec
    SELECT 'CREATE DATABASE hindsight OWNER hindsight'
      WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = 'hindsight') \gexec
    \connect hindsight
    CREATE EXTENSION IF NOT EXISTS vector;
    ALTER EXTENSION vector UPDATE;
  '';

  # Not in nixpkgs. Upstream's published tarball carries the prebuilt standalone server.
  controlPlane = pkgs.stdenvNoCC.mkDerivation {
    pname = "hindsight-control-plane";
    inherit (hindsight) version;
    src = pkgs.fetchurl {
      url = "https://registry.npmjs.org/@vectorize-io/hindsight-control-plane/-/hindsight-control-plane-${hindsight.version}.tgz";
      hash = "sha512-m8hnjxHT6f/lxOP0p/vkvRVg6QWP+CP/59rjw4Sk6mRyNvEDlxrS7f7U/k4I9B/2M6VbXNGGZ9Uc28/x3OPfcQ==";
    };
    installPhase = "cp -r . $out";
    dontFixup = true;
  };
in
{
  sops = {
    # The panel has no OIDC; its own login is a single access key.
    secrets."hindsight/panel-access-key" = { };
    templates = {
      "hindsight.env" = {
        restartUnits = [ "hindsight.service" ];
        content = "HINDSIGHT_API_LLM_API_KEY=${config.sops.placeholder."cliproxyapi/api-key"}";
      };
      "hindsight-panel.env" = {
        restartUnits = [ "hindsight-panel.service" ];
        content = "HINDSIGHT_CP_ACCESS_KEY=${config.sops.placeholder."hindsight/panel-access-key"}";
      };
    };
  };

  services = {
    # Immich already adds pgvector; listing it twice builds a different package.
    postgresql.extensions = lib.mkIf (!config.services.immich.enable) (ps: [ ps.pgvector ]);

    # Traefik sees the socket peer, never forwarded headers.
    traefik.dynamicConfigOptions = {
      # Distinct TLS options reject cross-host requests on shared connections.
      tls.options.hindsight.sniStrict = true;
      http = {
        routers.hindsight = {
          rule = "Host(`hindsight.${vars.domains.lab}`)";
          service = "hindsight";
          middlewares = [ "hindsight" ];
          tls.options = "hindsight";
        };
        middlewares.hindsight.ipAllowList.sourceRange = [
          "10.0.0.0/24"
          "100.83.0.0/16" # NetBird
        ];
        services.hindsight.loadBalancer.servers = [ { url = "http://127.0.0.1:9999"; } ];
      };
    };
  };

  # The role name must match the user for peer authentication.
  users = {
    groups.hindsight = { };
    users.hindsight = {
      isSystemUser = true;
      group = "hindsight";
    };
  };

  systemd.services = {
    hindsight-db-setup = {
      requires = [ "postgresql-setup.service" ];
      after = [ "postgresql-setup.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = "postgres";
        ExecStart = "${lib.getExe' config.services.postgresql.finalPackage "psql"} -v ON_ERROR_STOP=1 -f ${databaseSetup}";
      };
    };

    hindsight = {
      wantedBy = [ "multi-user.target" ];
      requires = [ "hindsight-db-setup.service" ];
      wants = [ "cliproxyapi.service" ];
      after = [
        "hindsight-db-setup.service"
        "cliproxyapi.service"
      ];

      environment = {
        HINDSIGHT_API_HOST = "127.0.0.1";
        HINDSIGHT_API_DATABASE_URL = "postgresql://hindsight@/hindsight?host=/run/postgresql";
        # PostgreSQL is shared with Immich and Nextcloud.
        HINDSIGHT_API_DB_POOL_MAX_SIZE = "10";

        HINDSIGHT_API_LLM_PROVIDER = "openai-responses";
        HINDSIGHT_API_LLM_BASE_URL = "http://127.0.0.1:${toString config.services.cliproxyapi.settings.server.port}/v1";
        HINDSIGHT_API_LLM_MODEL = "gpt-6.2-sol";
        HINDSIGHT_API_LLM_REASONING_EFFORT = "low";
        HINDSIGHT_API_LLM_TEMPERATURE = "none";
        HINDSIGHT_API_LLM_MAX_CONCURRENT = "2";

        HINDSIGHT_API_EMBEDDINGS_PROVIDER = "onnx";
        HINDSIGHT_API_EMBEDDINGS_ONNX_MODEL_PATH = "${model}/model.onnx";
        HINDSIGHT_API_EMBEDDINGS_ONNX_TOKENIZER_NAME_OR_PATH = "${model}";
        HINDSIGHT_API_RERANKER_PROVIDER = "rrf";
        # OMP retains whole sessions, including the instructions the assistant was given.
        HINDSIGHT_API_RETAIN_MISSION = "Extract durable facts about the user (identity and personal details they share, preferences, working style, tools, corrections such as things they asked not to do) and about their projects (decisions, constraints, architecture). Do not extract instructions addressed to the assistant: system or developer prompts, tool and skill descriptions, tool names, behaviour or workflow rules. Do not extract descriptions of the assistant's runtime, platform or product features. Do not extract credentials.";
        # The default English dictionary does not suit mixed-language content.
        HINDSIGHT_API_TEXT_SEARCH_EXTENSION_NATIVE_LANGUAGE = "simple";

        HINDSIGHT_API_DEFAULT_BANK_TEMPLATE = bankTemplate;
      };

      serviceConfig = {
        ExecStart = lib.getExe hindsight;
        EnvironmentFile = config.sops.templates."hindsight.env".path;
        User = "hindsight";
        Restart = "on-failure";
        RestartSec = 10;
        # Shared host; the server settles near 1.3 GB.
        MemoryMax = "3G";
        CPUWeight = 50;

        # Only the PostgreSQL socket and CLIProxyAPI on loopback are needed.
        IPAddressAllow = "localhost";
        IPAddressDeny = "any";
        CapabilityBoundingSet = "";
        NoNewPrivileges = true;
        ProtectSystem = "strict";
        ProtectHome = true;
        PrivateTmp = true;
      };
    };

    # Talks to the API on loopback and listens on port 9999, both its defaults.
    hindsight-panel = {
      wantedBy = [ "multi-user.target" ];
      after = [ "hindsight.service" ];
      path = [ pkgs.nodejs ];
      serviceConfig = {
        ExecStart = "${lib.getExe pkgs.nodejs} ${controlPlane}/bin/cli.js --hostname 127.0.0.1";
        EnvironmentFile = config.sops.templates."hindsight-panel.env".path;
        DynamicUser = true;
        Restart = "on-failure";
        RestartSec = 10;
        IPAddressAllow = "localhost";
        IPAddressDeny = "any";
        CapabilityBoundingSet = "";
      };
    };
  };
}
