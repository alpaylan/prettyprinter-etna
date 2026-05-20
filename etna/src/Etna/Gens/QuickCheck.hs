{-# LANGUAGE OverloadedStrings #-}
module Etna.Gens.QuickCheck where

import qualified Data.Text as T
import qualified Test.QuickCheck as QC

import Etna.Properties
  ( RibbonArgs(..)
  , FuseArgs(..)
  , AlterAnnArgs(..)
  , RtwArgs(..)
  , DocSpec(..)
  )

------------------------------------------------------------------------------
-- A small Doc generator (ported from upstream prettyprinter test/Test.hs).
-- Recursive frequency-weighted; depth-bounded via QC's 'sized' so we stay
-- in tractable territory.
------------------------------------------------------------------------------

genShortText :: QC.Gen T.Text
genShortText = do
  n  <- QC.chooseInt (1, 3)
  cs <- QC.vectorOf n (QC.elements alphaPool)
  pure (T.pack cs)
  where
    alphaPool =
         ['a' .. 'z']
      ++ ['A' .. 'Z']
      ++ ['0' .. '9']
      ++ "_-.,;:!?@#$%^&*()[]{}|+=`~"

genAnn :: QC.Gen Char
genAnn = QC.elements ['A' .. 'Z']

genDocSpec :: QC.Gen (DocSpec Char)
genDocSpec = QC.sized go
  where
    go n
      | n <= 1    = QC.frequency leaves
      | otherwise = QC.frequency (leaves ++ branches (n - 1))

    leaves =
      [ (4, DText <$> genShortText)
      , (4, DChar <$> QC.elements ['a' .. 'z'])
      , (1, pure DEmpty)
      , (1, pure DLine)
      , (1, pure DSoftLine)
      , (1, pure DSoftLine')
      , (1, pure DHardLine)
      ]

    branches n =
      [ (4, DCat   <$> go (n `div` 2) <*> go (n `div` 2))
      , (2, DGroup <$> go (n - 1))
      , (2, DAlign <$> go (n - 1))
      , (2, DNest  <$> QC.choose (0, 4) <*> go (n - 1))
      , (3, DAnnotate <$> genAnn <*> go (n - 1))
      , (2, DHSep <$> QC.resize n (QC.listOf (go (n `div` 2))))
      , (2, DVSep <$> QC.resize n (QC.listOf (go (n `div` 2))))
      ]

-- | Doc spec that is guaranteed to contain at least one annotation
-- node — used for the FuseAnnotatedDocs / AlterAnnotationsBalanced
-- properties, which 'Discard' otherwise.
genAnnotatedDocSpec :: QC.Gen (DocSpec Char)
genAnnotatedDocSpec = do
  ann <- genAnn
  inner <- QC.scale (max 0 . subtract 1) genDocSpec
  pure (DAnnotate ann inner)

------------------------------------------------------------------------------
-- Variant 1: ribbon_width_floor — vary lineLength, ribbon fraction, and
-- the two text fragments around the soft line break.
------------------------------------------------------------------------------

gen_ribbon_width_floor :: QC.Gen RibbonArgs
gen_ribbon_width_floor = do
  n      <- QC.choose (1, 40)
  fracN  <- QC.choose (1, 10)
  l      <- genShortText
  r      <- genShortText
  pure (RibbonArgs n fracN l r)

------------------------------------------------------------------------------
-- Variant 2: fuse_annotated_docs — annotated DocSpec.
------------------------------------------------------------------------------

gen_fuse_annotated_docs :: QC.Gen FuseArgs
gen_fuse_annotated_docs = FuseArgs <$> genAnnotatedDocSpec

------------------------------------------------------------------------------
-- Variant 3: alter_annotations_balanced — annotated DocSpec.
------------------------------------------------------------------------------

gen_alter_annotations_balanced :: QC.Gen AlterAnnArgs
gen_alter_annotations_balanced = AlterAnnArgs <$> genAnnotatedDocSpec

------------------------------------------------------------------------------
-- Variant 4: rtw_indent_blank_lines — list of indents (length 2..6).
------------------------------------------------------------------------------

gen_rtw_indent_blank_lines :: QC.Gen RtwArgs
gen_rtw_indent_blank_lines = do
  k  <- QC.choose (2, 6)
  is <- QC.vectorOf k (QC.choose (0, 8))
  pure (RtwArgs is)
