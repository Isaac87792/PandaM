//
//  main.m
//  PandaM
//
//  Created by Alex Crichton on 3/11/11.
//

#import "LegacyMigration.h"

int main(int argc, char *argv[]) {
  @autoreleasepool {
    PMMigrateLegacyDataIfNeeded();
  }
  return NSApplicationMain(argc,  (const char **) argv);
}
