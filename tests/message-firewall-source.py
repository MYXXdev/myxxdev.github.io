#!/usr/bin/env python3
# Message Firewall: the live hook (Companions/MYBMessageFirewall), its Shared store/rules/live-channel headers, and its Settings UI. Five
# releases of dispatch-chain and predicate guesses on the pipeline-component classes themselves (r59-r64) all installed cleanly and never
# fired; r65-r67 used Companions/MYBMessageProbe, fixed to stop losing its own target classes, to work outward from what's actually loaded.
# That named -[IMDiMessageIncomingMessageHandler handleMessageWithPipeline:input:completionBlock:] -- a named handler per message kind, with
# this one being the one for a plain message, not a receipt or command -- as the real entry point. These checks exist to keep the hook
# shape-checked before it ever installs, its diagnostics counters-only (the same standing privacy rule the probe follows), and the feature
# actually reachable from Settings -- not scaffolding that looks wired but does nothing.
import pathlib, re, sys
ROOT = pathlib.Path(__file__).resolve().parent.parent
FAILS = []
def need(cond, label):
    print(('ok  ' if cond else 'FAIL'), label)
    if not cond: FAILS.append(label)

mf_dir = ROOT / 'Companions' / 'MYBMessageFirewall'
tweak = (mf_dir / 'Tweak.m').read_text()
plist = (mf_dir / 'MYBMessageFirewall.plist').read_text()
makefile = (mf_dir / 'Makefile').read_text()
main_makefile = (ROOT / 'Makefile').read_text()
rules = (ROOT / 'Shared' / 'MYBMessageFirewallRules.h').read_text()
store = (ROOT / 'Shared' / 'MYBMessageFirewallStore.h').read_text()
wire = (ROOT / 'Shared' / 'MYBMessageFirewallList.h').read_text()
patterns = (ROOT / 'Shared' / 'MYBMessageFirewallPatterns.h').read_text()
ctrl = (ROOT / 'Preferences' / 'MYBFirewallController.m').read_text()

# ---- the hook targets the right process, the right method, and refuses to install on a shape it does not recognize ----
need('"imagent"' in plist, 'the hook injects into imagent, the same process the probe confirmed the pipeline runs in')
need('.xm' not in makefile and 'Tweak.m' in makefile, 'the hook is a plain tweak (class_replaceMethod), not a Logos hook file')
need('IMDiMessageIncomingMessageHandler' in tweak and 'handleMessageWithPipeline:input:completionBlock:' in tweak, 'the hook targets the exact class and the named per-message-kind handler the probe found')
need('class_getInstanceMethod' in tweak, 'the hook looks up the real method before touching it, never assumes it exists')
need('imp_implementationWithBlock' in tweak and 'class_replaceMethod' in tweak, 'the hook uses the same proven replacement technique as the Private Call Service hook, not a guess at a different one')
need('attribute((constructor))' in tweak.replace('__', '').replace(' ', '') or '__attribute__((constructor))' in tweak, 'the hook installs itself automatically when the dylib loads')
need('dispatch_after' in tweak and 'InstallHook(attempt + 1)' in tweak, 'the hook retries if the target class is not loaded yet, the same retry pattern the call hook uses')

# ---- a blocked message is dropped (never calls through, never invokes the completion block) -- every other message still runs unchanged ----
need('orig)(self_, sel, pipeline, input, completionBlock)' in tweak, 'every non-blocked message still runs the real implementation unchanged, completion block passed through untouched')

# ---- reads only what a block decision needs, never anything else about the message; writes only counters, never identifiers or content ----
forbidden = ['plainTextSubject]', 'richBody]', 'GUID]', 'messageItems]', 'participantIdentifiers]']
need(not any(f in tweak for f in forbidden), 'the hook reads only the fields its own decision needs (sender identifiers, plain body, isFromMe), nothing broader about the message')
need('isFromMe' in tweak, 'the hook never touches the user\'s own outgoing messages')
need(not any(bad in tweak for bad in ['fromIdentifier]);', 'Counters[fromIdentifier']), 'a sender identifier itself is never used as a counter key or logged verbatim')

# r59-r64 tried five dispatch-chain and predicate guesses on the pipeline-component classes themselves -- every attempt installed cleanly but
# "checked" (bumped unconditionally on every invocation, inside ShouldBlock) never once appeared, even right after a fresh test text post-reboot.
# r65-r67 then used the probe to work outward from what's actually loaded instead of guessing a 6th selector on those same classes, and found
# IMDiMessageIncomingMessageHandler -- a different class, never touched before r68 -- sitting in front of all of them with a named handler per
# message kind. handleMessageWithPipeline:input:completionBlock: is the one for a plain message; its shape (pipeline, input, completion block
# in, void out) is a dispatch method again, but a different one from every earlier attempt, so it needs its own hook function.
need('handleMessageWithPipeline:input:completionBlock:' in tweak, 'the hook now targets the named plain-message handler found by working outward from the probe, not another guess on the pipeline-component classes')
need('NSSelectorFromString(@"runWithInput:")' not in tweak and 'NSSelectorFromString(@"runIndividuallyWithInput:")' not in tweak and 'NSSelectorFromString(@"canSuppressMessageWithInput:")' not in tweak, 'the five disproven attempts are no longer actually hooked (the names may still appear in the history comment)')
need('IMAudioMessageProcessingPipelineComponent' not in tweak and 'IMStickerMessageProcessingPipelineComponent' not in tweak and 'IMTypingIndicatorProcessingPipelineComponent' not in tweak and 'IMBalloonPluginProcessingPipelineComponent' not in tweak, 'scope stays narrowed to plain text -- other message types (audio, stickers, typing indicators, app messages) are not touched by a feature that was never meant to affect them')
need('void (*)(id, SEL, id, id, id))orig' in tweak, 'the hook calls straight through to the real void-returning implementation, with all three of its own arguments, for every non-blocked message')

# r70: r69's scan found plain SMS intake (SMSServiceSession), a different door from the iMessage handler r68 hooked -- both are hooked now.

# r71: observe-only tracer across candidate intake/storage methods, because r68 and r70 each installed cleanly and were never called.
need('plainTextBody]' not in tweak and 'text]' not in tweak.replace('plainText]','').replace('AsText]',''), 'the tracer never reads message content')
need('HookSMSDictionary(sms, NSSelectorFromString(@"_receivedSMSDictionary:requiresUpload:isBeingReplayed:")' in tweak, 'r74: the real block sits on the SMS dictionary intake the r73 on-device trace proved a real SMS passes through')
need('dict[@"h"]' in tweak and 'part[@"data"]' in tweak and 'dict[@"k"]' in tweak, 'r74: sender and text are read from the SMS dictionary (h, k, data)')

# ---- the pure rules file never touches UIKit, hooks or file I/O, so it is testable and reusable from Settings and the hook alike ----
need('#import <UIKit' not in rules and 'class_' not in rules and 'NSFileManager' not in rules, 'the rules header stays pure: no UIKit, no runtime hooking, no file access')
need('MYBMFSenderKey' in rules and 'MYBPCKey' in rules, 'a sender identifier normalizes through the same proven phone-number key as Private Calls, falling back for non-phone handles')
need('"h:"' in rules, 'a non-phone identifier (an iMessage/email handle) is kept in its own namespace so it can never collide with a phone key')
need('MYBMFKeywordKey' in rules and 'lowercaseString' in rules, 'a keyword is normalized (trimmed, lowercased) before it is ever compared')
need('MYBMFTextMatches' in rules and 'MYBMFShouldBlock' in rules, 'the one block decision is a single pure function, reused by both the hook and (indirectly) the desktop tests')

# ---- store: its own file, its own switch, two independent lists, same locked read-merge-write cycle Private Calls/Call Firewall already proved ----
need('MYB_MF_KEY_SWITCH' in store and 'MYB_MF_KEY_SENDERS' in store and 'MYB_MF_KEY_KEYWORDS' in store, 'the store keeps a switch and two independent lists')
need('MYBPCLockTake' in store and 'MYBPCMerge' in store, 'the store reuses the exact same lock and merge primitives Private Calls and the Call Firewall already proved, not a new untested mechanism')

# ---- live channel: published fresh, read fresh by the hook -- no reboot needed to see a change, no stale-cache risk in the decision path ----
need('one.myxxdev.mybloxx.msgfirewall.live' in wire, 'the live channel has its own CFPreferences domain, separate from the Call Firewall\'s')
need('MYB_MFL_NAME' in wire and 'one.myxxdev.mybloxx.mfl' in wire, 'the live channel has its own mailbox namespace, separate from every other probe/hook in the project')
need('MYBMFLPublish' in wire and 'MYBMFLReadPublished' in wire, 'the live channel has both a publish side (Settings) and a read side (the hook)')

# ---- Settings: reachable, not scaffolding -- a real switch, two real drill-in lists, wired to the real store ----
need('"MYBMFSendersController"' in ctrl and '"MYBMFKeywordsController"' in ctrl, 'Settings has real drill-in pages for both blocked senders and keywords, not placeholder rows')
need('@"MESSAGES"' in ctrl, 'Settings groups the message-blocking rows under their own section, not folded into the call rules')
need('MYBMFSaveSwitch' in ctrl and 'MYBMFSaveSender' in ctrl and 'MYBMFSaveKeyword' in ctrl, 'every row in the new section is wired to an actual save function, not a no-op')
need('MYBMFAfterChange' in ctrl and 'MYBMFLPublish' in ctrl, 'every save republishes the live channel, so a change reaches imagent without a reboot, matching the Call Firewall\'s own guarantee')
need('MYB_MF_KEY_SWITCH' in ctrl and "toggle.key isEqualToString:MYB_MF_KEY_SWITCH" in ctrl.replace("[", "").replace("]", ""), 'the master switch writes to the message-firewall file specifically, not accidentally to the Call Firewall\'s')

# ---- bundled scam patterns: the real 55-rule set, split into junk/promotion/transaction, junk on by default and the rest off ----
need(patterns.count('MYB_MF_PATTERN_JUNK,@"category"') == 49, 'bundled patterns: 49 rules are categorized junk')
need(patterns.count('MYB_MF_PATTERN_PROMOTION,@"category"') == 4, 'bundled patterns: 4 rules are categorized promotion')
need(patterns.count('MYB_MF_PATTERN_TRANSACTION,@"category"') == 2, 'bundled patterns: 2 rules are categorized transaction')
need('NSRegularExpression' in patterns and 'regularExpressionWithPattern' in patterns, 'bundled patterns: compiled with the real regex engine, not a hand-rolled substring match')
need('MYB_MF_KEY_PATTERNS_JUNK' in store and 'MYB_MF_KEY_PATTERNS_PROMOTION' in store and 'MYB_MF_KEY_PATTERNS_TRANSACTION' in store, 'the store has an independent on/off setting per bundled category')
need('MYBMFEnabledPatternCategories' in store, 'the store exposes one function for which categories are currently active')
need('junk=%d' in wire and 'promo=%d' in wire and 'txn=%d' in wire, 'the live channel carries the three category flags, the same channel imagent actually reads (never the plist file directly)')

# ---- the hook compiles the bundled patterns once, at install time, never per message ----
start_block = tweak[tweak.index('static void Start(void)'):] if 'static void Start(void)' in tweak else ''
should_block_block = tweak[tweak.index('static BOOL ShouldBlock'):tweak.index('static void InstallHook')] if 'static BOOL ShouldBlock' in tweak and 'static void InstallHook' in tweak else ''
need('MYBMFCompileBundledPatterns' in start_block, 'the bundled patterns are compiled once, in the constructor/install path')
need('MYBMFCompileBundledPatterns' not in should_block_block, 'the per-message decision path never recompiles the bundled patterns -- it only matches against the cached compiled set')
need('MYBMFCompiledPatternsMatch' in should_block_block, 'the per-message decision actually checks the bundled patterns, not just the sender/keyword lists')

# ---- Settings: the three categories are individually reachable and wired to the real store, not just imported data sitting unused ----
need('"MYBMFPatternsController"' in ctrl, 'Settings has a real drill-in page for the bundled scam patterns')
need('MYB_MF_KEY_PATTERNS_JUNK' in ctrl and 'MYB_MF_KEY_PATTERNS_PROMOTION' in ctrl and 'MYB_MF_KEY_PATTERNS_TRANSACTION' in ctrl, 'Settings exposes all three categories as their own switches')
need('MYBMFSavePatternCategory' in ctrl, 'every category switch is wired to an actual save function, not a no-op')
need('"Known Scam Patterns"' in ctrl, 'the overview links to the scam-patterns page by name, not buried or unreachable')

# ---- r78: Blocked Texts / Blocked Calls log, allowed senders, clickable tiles ----
blocklog = open('Shared/MYBBlockLog.h').read()
calltweak = open('Companions/MYBPrivateCallService/Tweak.m').read()
need('MYBBLAppend(NO,' in tweak, 'every blocked text is appended to the on-device log from the single decision point')
need('MYBCSigSend(key,' in calltweak, 'every blocked call is appended to the on-device log from the Call Firewall decision')
need('MYBMFParseAllowed(published)' in tweak and tweak.index('MYBMFParseAllowed(published)') < tweak.index('BOOL senderMatch'), 'an allowed sender is checked before any block rule')
need('MYBBLClear' in ctrl and 'MYBBLHide' in ctrl, 'Settings can clear the log and remove one entry')
need('MYBBLClear' in blocklog and 'CFPreferencesSetAppValue' in blocklog, 'the log is written with CFPreferences from the hooks and cleared via Settings-side tombstones')
need('tapTile:(NSInteger)index{\n if(index==0' in ctrl and 'MYBBlockedCallsController new' in ctrl and 'MYBBlockedTextsController new' in ctrl, 'the Calls Blocked and Texts Blocked tiles open their logs')
need('MYB_MF_KEY_LOGBODIES' in ctrl and 'MYBMFParseLogBodies' in tweak, 'the Keep Message Text in Log switch is honored by the hook')
need('MYBPSCallsPrefCount' in open('Shared/MYBProtectionStats.h').read(), 'the calls counter has the same sandbox-safe fallback as the texts counter')

# ---- r79: the clean hook ----
need('HookSMSDictionary' in tweak and '_receivedSMSDictionary:requiresUpload:isBeingReplayed:' in tweak, 'SMS is intercepted at the proven dictionary stage')
need('handleMessageWithPipeline:input:completionBlock:' in tweak and 'HookHandleMessage' in tweak, 'iMessage is intercepted at its proven handler')
need('CheckedMethod(cls, sel, \'v\', 5)' in tweak, 'a hook installs only when the live method has the expected shape')
need(all(w not in tweak for w in ['Counters','Report(','TraceHook','InstallTraces','leakStack','CallerNames','HookCanStore','HookSMSPlain','NoteKeysOnce']), 'no diagnostics, tracer or backstop remain in the hook')
need('if (ShouldBlock(input)) return;' in tweak and 'if (ShouldBlockValues(' in tweak, 'a blocked message is dropped without calling the real implementation')
need(tweak.count('ShouldBlockValues(')>=3, 'iMessage and SMS share one decision function')

print(f'\n{len(FAILS)} failed' if FAILS else '\nAll message-firewall source checks passed.')
sys.exit(1 if FAILS else 0)
