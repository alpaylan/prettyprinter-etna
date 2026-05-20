{-# LANGUAGE FlexibleContexts #-}
{-# LANGUAGE FlexibleInstances #-}
{-# LANGUAGE MultiParamTypeClasses #-}
{-# LANGUAGE OverloadedStrings #-}

module Etna.Gens.SmallCheck where

import qualified Data.Text as T
import qualified Test.SmallCheck.Series as SC

import Etna.Properties
  ( RibbonArgs(..)
  , FuseArgs(..)
  , AlterAnnArgs(..)
  , RtwArgs(..)
  , DocSpec(..)
  )

------------------------------------------------------------------------------
-- DocSpec series.  We hand-write the Serial instance since we want the
-- annotation parameter pinned to 'Char' (the property uses Char tags).
--
-- SmallCheck enumerates up to a configurable depth.  Each 'cons*' costs
-- one unit of depth, so the recursive constructors are reached at the
-- driver's chosen depth (5 in app/Main.hs).
------------------------------------------------------------------------------

-- | Short alphanumeric text leaf, depth-bounded length.
shortText :: Monad m => SC.Series m T.Text
shortText = SC.generate $ \_d -> map T.pack ["a", "ab", "x9", "Z", "K"]

annTag :: Monad m => SC.Series m Char
annTag = SC.generate $ \_d -> ['A', 'B', 'Z']

leafChar :: Monad m => SC.Series m Char
leafChar = SC.generate $ \_d -> ['a', 'b', 'x']

instance Monad m => SC.Serial m (DocSpec Char) where
  series =
        SC.cons0 DEmpty
    SC.\/ SC.cons0 DLine
    SC.\/ SC.cons0 DSoftLine
    SC.\/ SC.cons0 DSoftLine'
    SC.\/ SC.cons0 DHardLine
    SC.\/ SC.cons0 (DText (T.pack "ab"))
    SC.\/ SC.cons0 (DChar 'x')
    -- The recursive constructors are kept but each DAnnotate body
    -- recurses into 'series' which is depth-bounded by SmallCheck.
    -- We deliberately omit DCat/DHSep/DVSep at the top level to keep
    -- the search space tractable at depth 5 — the bug-relevant shapes
    -- (annotated leaves, plain leaves) are still enumerated.
    SC.\/ SC.decDepth (DGroup <$> SC.series)
    SC.\/ SC.decDepth (DAlign <$> SC.series)
    SC.\/ SC.decDepth (DAnnotate <$> annTag SC.<~> SC.series)

------------------------------------------------------------------------------
-- Variant 1
------------------------------------------------------------------------------

series_ribbon_width_floor :: Monad m => SC.Series m RibbonArgs
series_ribbon_width_floor = do
  n     <- SC.generate (\d -> [1 .. min (d + 2) 20])
  fracN <- SC.generate (\_ -> [1, 3, 5, 7, 10])
  l     <- shortText
  r     <- shortText
  pure (RibbonArgs n fracN l r)

------------------------------------------------------------------------------
-- Variant 2
------------------------------------------------------------------------------

series_fuse_annotated_docs :: Monad m => SC.Series m FuseArgs
series_fuse_annotated_docs = do
  ann   <- annTag
  inner <- SC.series
  pure (FuseArgs (DAnnotate ann inner))

------------------------------------------------------------------------------
-- Variant 3
------------------------------------------------------------------------------

series_alter_annotations_balanced :: Monad m => SC.Series m AlterAnnArgs
series_alter_annotations_balanced = do
  ann   <- annTag
  inner <- SC.series
  pure (AlterAnnArgs (DAnnotate ann inner))

------------------------------------------------------------------------------
-- Variant 4
------------------------------------------------------------------------------

series_rtw_indent_blank_lines :: Monad m => SC.Series m RtwArgs
series_rtw_indent_blank_lines = do
  k  <- SC.generate (\d -> [2 .. min (d + 2) 4])
  is <- replicateSeries k (SC.generate (\d -> [0 .. min (d + 1) 4]))
  pure (RtwArgs is)

-- | 'replicateM' for SmallCheck Series.
replicateSeries :: Monad m => Int -> SC.Series m a -> SC.Series m [a]
replicateSeries n s
  | n <= 0    = pure []
  | otherwise = (:) <$> s <*> replicateSeries (n - 1) s
