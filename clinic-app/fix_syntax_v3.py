
import os

file_path = r'c:\Users\asus\.gemini\antigravity\scratch\mikrotik_manager\lib\widgets\dicom_viewer_widget.dart'

with open(file_path, 'r', encoding='utf-8') as f:
    lines = f.readlines()

# Line 451 is ),
# Line 452 is ), (Positioned.fill)
# Line 453 is ], (Stack 434)
# Line 454 is ), (RepaintBoundary)
# Line 455 is ), (Stack 430 child of GestureDetector)
# Line 456 is ], (Stack 430 children)
# Line 457 is ), (Stack 430)
# Line 458 is ), (GestureDetector)
# Line 459 is ), (AbsorbPointer)
# Line 460 is ), (Center)
# Line 461 is ), (InteractiveViewer)

# We need:
# 462: ), (Expanded)
# 463: ], (Column children)
# 464: ), (Column)

lines[451] = "                                    ),\n"
lines[452] = "                                  ),\n"
lines[453] = "                                ],\n"
lines[454] = "                              ),\n"
lines[455] = "                            ),\n"
lines[456] = "                          ),\n"
lines[457] = "                        ),\n"
lines[458] = "                      ),\n"
lines[459] = "                    ),\n"
lines[460] = "                  ),\n"
lines[461] = "                ),\n"
lines.insert(462, "              ],\n")
lines.insert(463, "            ),\n")

with open(file_path, 'w', encoding='utf-8') as f:
    f.writelines(lines)
print("Updated lines and inserted closing brackets.")
