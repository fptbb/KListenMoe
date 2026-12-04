import os
import zipfile

def build_plasmoid():
    output_file = "./klistenmoe.plasmoid"
    allowed_paths = ["metadata.json", "contents"]
    
    # limits the archive to runtime requirements
    with zipfile.ZipFile(output_file, 'w', zipfile.ZIP_DEFLATED) as zipf:
        for path in allowed_paths:
            if os.path.isfile(path):
                zipf.write(path)
            elif os.path.isdir(path):
                for root, _, files in os.walk(path):
                    for file in files:
                        file_path = os.path.join(root, file)
                        zipf.write(file_path)
                        
    print(f"Packaged {output_file}")

if __name__ == "__main__":
    build_plasmoid()