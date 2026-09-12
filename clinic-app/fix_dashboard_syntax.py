import sys

file_path = r'c:\Users\asus\.gemini\antigravity\scratch\mikrotik_manager\lib\screens\dashboard_screen.dart'

with open(file_path, 'r', encoding='utf-8') as f:
    lines = f.readlines()

new_lines = []
for i in range(len(lines)):
    line = lines[i]
    # Fix the missing GridView return
    if '];' in line and i < len(lines) - 2 and ');' in lines[i+1] and '}' in lines[i+2]:
        if 'actions' in lines[i-1] or 'actions' in lines[max(0, i-50):i]: # Basic check for actions list closure
            new_lines.append(line)
            new_lines.append('\n')
            new_lines.append('    return GridView.count(\n')
            new_lines.append('      shrinkWrap: true,\n')
            new_lines.append('      physics: const NeverScrollableScrollPhysics(),\n')
            new_lines.append('      crossAxisCount: 2,\n')
            new_lines.append('      crossAxisSpacing: 16,\n')
            new_lines.append('      mainAxisSpacing: 16,\n')
            new_lines.append('      childAspectRatio: 1.5,\n')
            new_lines.append('      children: actions,\n')
            new_lines.append('    );\n')
            # Skip the corrupt line 331 (which was the lonely ');')
            continue 
    
    # Check for the ); line that should be skipped if we just added the GridView
    if line.strip() == ');' and i > 0 and '];' in lines[i-1]:
        continue

    new_lines.append(line)

with open(file_path, 'w', encoding='utf-8') as f:
    f.writelines(new_lines)

print("Fixed syntax errors in dashboard_screen.dart")
