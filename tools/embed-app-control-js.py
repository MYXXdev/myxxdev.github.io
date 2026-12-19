import json
from pathlib import Path
root=Path(__file__).resolve().parents[1]
js=(root/'Companions/SuperSpeedAds/Acceleration.js').read_text()
header='// Generated from Acceleration.js; do not edit.\nstatic NSString *MBXAccelerationScript(BOOL active){return [@'+json.dumps(js)+' stringByReplacingOccurrencesOfString:@"__MYB_INITIAL_ENABLED__" withString:active?@"true":@"false"]; }\n'
(root/'Companions/SuperSpeedAds/Acceleration.generated.h').write_text(header)
