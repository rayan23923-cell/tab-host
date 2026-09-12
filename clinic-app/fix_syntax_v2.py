
import re

file_path = r'c:\Users\asus\.gemini\antigravity\scratch\mikrotik_manager\lib\widgets\dicom_viewer_widget.dart'

with open(file_path, 'r', encoding='utf-8') as f:
    content = f.read()

# Match the specific pattern regardless of exact space count
pattern = r'Positioned\.fill\(\s+child: CustomPaint\(\s+painter: AdvancedDicomPainter\([\s\S]+?\)\s+\)\s+\)\s+\],\s+\)\s+\)\s+\)\s+\)\s+\)\s+\)\s+\)'
# Wait, let's just target the problematic end part.

target = r'(\s+)\],\s+\)\s+\),\s+\)\s+\)\s+\)\s+\)\s+\)\s+\)'
# Match: ], ) ), ) ) ) ) ) )
# Actually let's find line 452 onwards.

with open(file_path, 'r', encoding='utf-8') as f:
    lines = f.readlines()

# Line 452 index is 451.
# 452:                                 ),
# 453:                               ],
# 454:                             ),
# 455:                           ),
# 456:                       ),
# 457:                     ),
# 458:                   ),
# 459:                 ),
# 460:               ),

lines[451] = "                                ),\n"
lines[452] = "                              ],\n"
lines[453] = "                            ),\n"
lines[454] = "                          ),\n"
lines[455] = "                        ],\n"
lines[456] = "                      ),\n"
lines[457] = "                    ),\n"
lines[458] = "                  ),\n"
lines[459] = "                ),\n"
lines[460] = "              ),\n"

with open(file_path, 'w', encoding='utf-8') as f:
    f.writelines(lines)
print("Updated lines by index.")
