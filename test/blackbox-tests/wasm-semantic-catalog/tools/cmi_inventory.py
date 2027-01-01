"""Read actual CMI CRCs and declaration UIDs with the pinned reader."""
from hashlib import sha256
import json
import subprocess
from pathlib import Path


def read_inventory(root, reader, units, output_root=None):
    artifacts = [{"scenario": name, "path": str(Path(prefix).with_suffix(".cmi")),
                  "owner_file_sha256": sha256(Path(prefix).with_suffix(".cmi").read_bytes()).hexdigest()}
                 for name, prefix in units.items() if Path(prefix).with_suffix(".cmi").is_file()]
    if not artifacts:
        return {"reader": str(reader), "artifacts": [], "errors": []}
    argv = [str(reader)]
    include_dirs = sorted({str(Path(row["path"]).parent) for row in artifacts} |
                          {str(Path(root) / relative) for relative in [
                              "_build/default/jscomp/stdlib/.stdlib.objs/melange",
                              "_build/default/jscomp/runtime/.js.objs/melange"]})
    for directory in include_dirs:
        argv.extend(["-I", directory])
    argv.extend(row["path"] for row in artifacts)
    try:
        process = subprocess.run(argv, cwd=root, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                                 text=True, timeout=60)
    except (OSError, subprocess.TimeoutExpired) as error:
        return {"reader": str(reader), "errors": [{"host": str(error)}], "artifacts": artifacts}
    rows, errors = [], []
    if process.returncode != 0:
        errors.append({"exit_code": process.returncode, "stderr": process.stderr})
    else:
        try:
            decoded = json.loads(process.stdout)
            if not isinstance(decoded, list) or len(decoded) != len(artifacts):
                raise ValueError("CMI reader output count does not match inputs")
            rows = decoded
        except (json.JSONDecodeError, ValueError) as error:
            errors.append(str(error))
    for location, observed in zip(artifacts, rows):
        location.update(observed)
    owners = {}
    for row in artifacts:
        if row.get("name"):
            owners.setdefault(row["name"], []).append(row)
    for row in artifacts:
        for imported in row.get("imports", []):
            candidates = owners.get(imported.get("name"), [])
            # CMI self-import CRC is the signature CRC of this exact physical
            # artifact. Two prototypes may intentionally share a module name.
            if row.get("name") == imported.get("name"):
                candidates = [row]
            if len(candidates) == 1:
                owner = candidates[0]
                imported["resolved_owner_path"] = owner["path"]
                imported["resolved_owner_crc"] = owner.get("owner_crc")
                imported["resolved_signature_crc"] = owner.get("signature_crc")
                imported["signature_crc_matches"] = imported.get("crc") == owner.get("signature_crc")
                imported["resolution"] = "matched" if imported["signature_crc_matches"] else "mismatched"
                if not imported["signature_crc_matches"]:
                    errors.append({"signature_crc_mismatch": row["path"], "import": imported["name"]})
            elif len(candidates) > 1:
                imported["resolution"] = "ambiguous"
                imported["resolved_owner_candidates"] = [candidate["path"] for candidate in candidates]
                errors.append({"ambiguous_import_provider": row["path"], "import": imported["name"]})
            else:
                imported["resolution"] = "unresolved-in-this-inventory"
    process_info = {"argv": argv, "exit_code": process.returncode}
    if output_root is not None:
        Path(output_root, "logs").mkdir(exist_ok=True)
        Path(output_root, "logs", "cmi.inventory.stdout").write_text(process.stdout)
        Path(output_root, "logs", "cmi.inventory.stderr").write_text(process.stderr)
    return {"reader": str(reader), "process": process_info,
            "provenance": "Cmi_format.read_cmi plus Env.read_signature; owner_file_sha256 is the physical CMI's SHA-256, owner_crc is Digest.file, while signature_crc and import CRCs are interface-signature digests from cmi_crcs",
            "artifacts": artifacts, "errors": errors}
