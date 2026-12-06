# Canonicalization, signing and package manifests (trestle 5.x)

## canonicalize

`trestle canonicalize -f file.json [-o out.json]` writes RFC 8785 canonical JSON, to stdout if there's no `-o`. It parses raw JSON rather than OSCAL models, so it works on any JSON. Signing uses the same canonical form, so whitespace and key-order changes don't break a signature.

## Beta features

`sign`/`verify` belong to the beta feature `json-signing`. `generate-manifest`/`sign-manifest`/`verify-manifest` belong to `json-manifest-signing`. Without the feature, the command stops and prints the `trestle beta enable …` line to run.

- `trestle beta query [--verbose]`: list beta features and whether each is enabled.
- `trestle beta enable <feature|all>` / `trestle beta disable <feature|all>`: inside a workspace this writes `.trestle/config.ini` (`[beta] enabled_features = …`). Outside one, it writes `~/.config/trestle/beta.ini` (or `$XDG_CONFIG_HOME/trestle/beta.ini`).
- Add `--beta` to a single command to run it once without changing any config. Prefer this unless the user wants the feature on permanently.

## Keys

Run these only when the user asks for keys. Never print or commit a private key.

```bash
openssl genpkey -algorithm ed25519 -out private.pem
openssl pkey -in private.pem -pubout -out public.pem
chmod 600 private.pem
```

RSA PEM keys also work. For an encrypted key, put the password in an environment variable and pass `--key-password-env VAR`. Never put the password itself on the command line.

## sign / verify (detached DSSE envelope, in-toto Statement)

```bash
trestle sign   -f catalog.json --private-key private.pem -o catalog.json.dsse [--digest-algorithm SHA-384] [--subject-name NAME] [--overwrite] --beta
trestle verify -f catalog.json --signature catalog.json.dsse --public-key public.pem [--subject-name NAME] --beta
```

- `sign` won't overwrite an existing envelope unless you pass `--overwrite`. It never modifies the input file.
- The subject name defaults to the input file's name. A file renamed after signing fails verification unless you pass `--subject-name <original name>`. The same applies when the file was signed with a custom `--subject-name`.
- `verify` prints nothing on success. On failure it prints an `ERROR: Error while verifying JSON signature: …` line.
- On `verify`, `--digest-algorithm` only restricts which algorithm is accepted. Normally the algorithm is detected from the signed Statement.

## Package manifests

```bash
trestle generate-manifest -f system-security-plans/acme/system-security-plan.json \
  --include component-definitions/web/component-definition.json -o package.json --beta
trestle sign-manifest   --manifest package.json --private-key private.pem -o package.dsse --beta
trestle verify-manifest --manifest package.json --signature package.dsse --public-key public.pem --beta
```

- Discovery follows these links: assessment results → assessment plan → SSP; POA&M → SSP; SSP → profile or catalog; profile → profile or catalog; component-definition imports and sources; mapping collection → its catalog or profile. Component definitions used by an SSP are not discoverable from it, so pass them with `--include`.
- Local dependencies must sit under the manifest's directory. Remote (https/sftp) dependencies are fetched into `remote/` as canonical JSON. Review them before signing.
- Limits: 1,000 artifacts, 64 dependency levels, 50 MiB per remote file and 500 MiB in total. Private-network hosts are blocked unless you pass `--allow-private-uris`. Loopback, link-local and cloud-metadata hosts are always blocked.
- The manifest needs `primaryArtifact`, unique artifact `name`s, and `uri`s that point to existing local JSON files. One digest algorithm applies to every artifact. Verification checks package digests only; per-document signatures aren't part of this flow yet.
