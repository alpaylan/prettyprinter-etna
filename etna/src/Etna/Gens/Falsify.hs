{-# LANGUAGE OverloadedStrings #-}
module Etna.Gens.Falsify where

import           Data.List.NonEmpty (NonEmpty(..))
import qualified Data.Text as T
import qualified Test.Falsify.Generator as F
import qualified Test.Falsify.Range as FR

import Etna.Properties
  ( RibbonArgs(..)
  , FuseArgs(..)
  , AlterAnnArgs(..)
  , RtwArgs(..)
  , DocSpec(..)
  )

ne :: [a] -> NonEmpty a
ne []     = error "Etna.Gens.Falsify.ne: empty list"
ne (x:xs) = x :| xs

------------------------------------------------------------------------------
-- DocSpec generator.  Falsify lacks built-in size control; we keep the
-- recursion shallow by gating recursive constructors with an explicit
-- depth counter.
------------------------------------------------------------------------------

genShortText :: F.Gen T.Text
genShortText = do
  n  <- F.inRange (FR.between (1 :: Word, 3))
  cs <- F.list (FR.between (n, n)) (F.elem (ne alphaPool))
  pure (T.pack cs)
  where
    alphaPool =
         ['a' .. 'z']
      ++ ['A' .. 'Z']
      ++ ['0' .. '9']
      ++ "_-.,;:!?@#$%^&*()[]{}|+=`~"

genAnn :: F.Gen Char
genAnn = F.elem (ne ['A' .. 'Z'])

genDocSpecAt :: Int -> F.Gen (DocSpec Char)
genDocSpecAt depth
  | depth <= 0 = leaf
  | otherwise  = F.frequency $
        leafFreqs
     ++ branchFreqs
  where
    leaf = F.frequency leafFreqs
    leafFreqs =
      [ (4, DText <$> genShortText)
      , (4, DChar <$> F.elem (ne ['a' .. 'z']))
      , (1, pure DEmpty)
      , (1, pure DLine)
      , (1, pure DSoftLine)
      , (1, pure DSoftLine')
      , (1, pure DHardLine)
      ]
    branchFreqs =
      [ (4, DCat   <$> genDocSpecAt (depth - 1) <*> genDocSpecAt (depth - 1))
      , (2, DGroup <$> genDocSpecAt (depth - 1))
      , (2, DAlign <$> genDocSpecAt (depth - 1))
      , (2, DNest  <$> (fromIntegral <$> F.inRange (FR.between (0 :: Word, 4)))
                  <*> genDocSpecAt (depth - 1))
      , (3, DAnnotate <$> genAnn <*> genDocSpecAt (depth - 1))
      , (2, DHSep <$> F.list (FR.between (0 :: Word, 3))
                             (genDocSpecAt (depth - 1)))
      , (2, DVSep <$> F.list (FR.between (0 :: Word, 3))
                             (genDocSpecAt (depth - 1)))
      ]

genDocSpec :: F.Gen (DocSpec Char)
genDocSpec = genDocSpecAt 3

genAnnotatedDocSpec :: F.Gen (DocSpec Char)
genAnnotatedDocSpec = do
  ann   <- genAnn
  inner <- genDocSpecAt 2
  pure (DAnnotate ann inner)

------------------------------------------------------------------------------
-- Variant 1
------------------------------------------------------------------------------

gen_ribbon_width_floor :: F.Gen RibbonArgs
gen_ribbon_width_floor = do
  n     <- F.inRange (FR.between (1 :: Int, 40))
  fracN <- F.inRange (FR.between (1 :: Int, 10))
  l     <- genShortText
  r     <- genShortText
  pure (RibbonArgs n fracN l r)

------------------------------------------------------------------------------
-- Variant 2
------------------------------------------------------------------------------

gen_fuse_annotated_docs :: F.Gen FuseArgs
gen_fuse_annotated_docs = FuseArgs <$> genAnnotatedDocSpec

------------------------------------------------------------------------------
-- Variant 3
------------------------------------------------------------------------------

gen_alter_annotations_balanced :: F.Gen AlterAnnArgs
gen_alter_annotations_balanced = AlterAnnArgs <$> genAnnotatedDocSpec

------------------------------------------------------------------------------
-- Variant 4
------------------------------------------------------------------------------

gen_rtw_indent_blank_lines :: F.Gen RtwArgs
gen_rtw_indent_blank_lines = do
  is <- F.list (FR.between (2 :: Word, 6))
                (F.inRange (FR.between (0 :: Int, 8)))
  pure (RtwArgs is)
