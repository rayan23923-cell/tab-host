
import os

file_path = r'c:\Users\asus\.gemini\antigravity\scratch\mikrotik_manager\lib\widgets\dicom_viewer_widget.dart'

with open(file_path, 'r', encoding='utf-8') as f:
    content = f.read()

# Target area is around 'Positioned.fill' and 'GestureDetector'
# We want to fix the closing sequence.

old_block = """                                  ),
                                ),
                              ],
                            ),
                          ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),"""

new_block = """                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),"""

if old_block in content:
    content = content.replace(old_block, new_block)
    with open(file_path, 'w', encoding='utf-8') as f:
        f.write(content)
    print("Fixed syntax.")
else:
    print("Old block not found.")
