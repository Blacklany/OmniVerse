#import "GeneratedPluginRegistrant.h"

// nodejs-mobile (NodeMobile.xcframework) entry point. Declared directly
// instead of #import <NodeMobile/NodeMobile.h> so the build does not
// depend on the xcframework shipping a module map / header layout; the
// symbol is resolved at link time from the embedded framework.
// Upstream NodeMobile.h declares exactly this signature.
int node_start(int argc, char *argv[]);
