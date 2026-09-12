import sys

file_path = r'c:\Users\asus\.gemini\antigravity\scratch\mikrotik_manager\lib\screens\dashboard_screen.dart'

with open(file_path, 'r', encoding='utf-8') as f:
    content = f.read()

# Target the exact corrupt block
corrupt_block = """      ];
    );
  }"""

# Correct block
correct_block = """    ];

    return GridView.count(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisCount: 2,
      crossAxisSpacing: 16,
      mainAxisSpacing: 16,
      childAspectRatio: 1.5,
      children: actions,
    );
  }"""

if corrupt_block in content:
    new_content = content.replace(corrupt_block, correct_block)
    with open(file_path, 'w', encoding='utf-8') as f:
        f.write(new_content)
    print("Successfully fixed dashboard_screen.dart")
else:
    print("Corrupt block not found exactly. Checking for variants...")
    # Try with slightly different whitespace if needed
    import re
    new_content = re.sub(r'\];\s*\);\s*\}', correct_block, content)
    if new_content != content:
        with open(file_path, 'w', encoding='utf-8') as f:
            f.write(new_content)
        print("Successfully fixed dashboard_screen.dart using regex")
    else:
        print("Failed to find corrupt block even with regex")
