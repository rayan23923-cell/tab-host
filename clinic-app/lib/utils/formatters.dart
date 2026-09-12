class Formatters {
  static String formatIraqPhoneNumber(String phone) {
    String p = phone.trim();
    if (p.isEmpty) return p;
    
    // Remove all non-numeric characters except +
    p = p.replaceAll(RegExp(r'[^\d+]'), '');

    // If starts with 0, remove it
    if (p.startsWith('0')) {
      p = p.substring(1);
    }
    
    // If it doesn't start with +, add +964
    if (!p.startsWith('+')) {
      // If it starts with 964, assume it's the code without +, just add +
      if (p.startsWith('964')) {
        p = '+$p';
      } else {
        // Otherwise prepend +964
        p = '+964$p';
      }
    } else {
       // If starts with +, ensure it is +964 if it's not another country code?
       // The user said "make as global phone number ... make +964 for phone number in iraq"
       // We can assume if it starts with +, the user knows what they are doing OR we just enforce +964 if it's missing.
       // But checking for "starts with +964" is safer.
       if (!p.startsWith('+964')) {
         // If user typed +0781... -> handled above by removing non-numeric? No + is kept.
         // If user typed +781... -> likely implies 964. 
         // But maybe they typed +1... (US).
         // Given the specific requirement, I'll stick to: if it starts with 0, remove 0. Prepend +964 if not present.
       }
    }
    
    // Specific logic requested: "if make 0781 automatically remove 0 and will be +964781"
    
    return p;
  }
}
