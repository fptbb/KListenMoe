import json
import os
import shutil
import subprocess
import sys
import glob

def main():
    metadata_path = "metadata.json"
    source_locale_dir = "locale"
    dest_locale_dir = os.path.join("contents", "locale")

    # reads metadata to get the plugin id for the domain name
    try:
        with open(metadata_path, "r", encoding="utf-8") as f:
            metadata = json.load(f)
    except FileNotFoundError:
        print(f"Error: {metadata_path} not found.")
        sys.exit(1)
    except json.JSONDecodeError:
        print(f"Error: {metadata_path} contains invalid JSON.")
        sys.exit(1)

    plugin_id = metadata.get("KPlugin", {}).get("Id")
    if not plugin_id:
        print("Error: Could not find KPlugin -> Id in metadata.json.")
        sys.exit(1)

    # plasma applets conventionally prefix their locale domains
    domain_name = f"plasma_applet_{plugin_id}"
    print(f"Domain name resolved to: {domain_name}")

    if not os.path.exists(source_locale_dir):
        print(f"Error: Source directory '{source_locale_dir}' does not exist.")
        sys.exit(1)

    # clears the old contents/locale directory if it exists
    if os.path.exists(dest_locale_dir):
        print(f"Clearing old directory: {dest_locale_dir}")
        shutil.rmtree(dest_locale_dir)

    po_files = glob.glob(os.path.join(source_locale_dir, "*.po"))
    if not po_files:
        print(f"No .po files found in {source_locale_dir}/")
        sys.exit(0)

    # compiles each .po file to the proper destination
    for po_file in po_files:
        lang_code = os.path.splitext(os.path.basename(po_file))[0]

        lc_messages_dir = os.path.join(dest_locale_dir, lang_code, "LC_MESSAGES")
        os.makedirs(lc_messages_dir, exist_ok=True)

        mo_file = os.path.join(lc_messages_dir, f"{domain_name}.mo")

        print(f"Compiling {lang_code}.po -> {mo_file}")

        try:
            result = subprocess.run(
                ["msgfmt", po_file, "-o", mo_file],
                capture_output=True,
                text=True,
                check=True
            )
        except FileNotFoundError:
            print("Error: 'msgfmt' command not found. Ensure gettext is installed.")
            sys.exit(1)
        except subprocess.CalledProcessError as e:
            print(f"Error compiling {lang_code}.po:\n{e.stderr}")
            sys.exit(1)

    print("Locales compiled successfully.")

if __name__ == "__main__":
    main()