#!/usr/bin/env python3
"""Render the canonical MYbloXX® One. ribbon for the privacy cover and shield sheet."""
import base64
import subprocess
from pathlib import Path

root = Path(__file__).resolve().parents[1]
svg = (root / "Brand/MYBRibbon.svg").read_text()
svg = svg.replace('fill="white"', 'fill="#b386ed"')
png = subprocess.run(
    ["rsvg-convert", "-w", "360", "-h", "360"],
    input=svg.encode(), stdout=subprocess.PIPE, check=True,
).stdout
data = base64.b64encode(png).decode()
(root / "Shared/MYBShieldMark.h").write_text(
    f'''#pragma once
// Generated from Brand/MYBRibbon.svg by tools/generate-shield-mark.py.
#import <UIKit/UIKit.h>
static inline UIImage *MYBShieldMarkImage(void) {{
 static UIImage *image;
 static dispatch_once_t once;
 dispatch_once(&once, ^{{
  NSData *bytes = [[NSData alloc] initWithBase64EncodedString:@"{data}" options:0];
  image = bytes ? [UIImage imageWithData:bytes scale:3] : nil;
 }});
 return image;
}}
'''
)
