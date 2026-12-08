//
//  LegacyMigration.h
//  PandaM
//

#import <Foundation/Foundation.h>

/// Copies settings, the saved Pandora and Last.fm sign-ins, and saved state
/// from the app's earlier names (ApolloGene, Hermes) to PandaM's. Runs once,
/// before anything reads settings. The old copies are left untouched, so
/// going back to the old app loses nothing.
void PMMigrateLegacyDataIfNeeded(void);
