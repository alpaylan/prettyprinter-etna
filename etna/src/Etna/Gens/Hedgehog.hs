{-# LANGUAGE OverloadedStrings #-}
module Etna.Gens.Hedgehog where

import qualified Data.Text as T
import           Hedgehog (Gen)
import qualified Hedgehog.Gen as Gen
import qualified Hedgehog.Range as Range

import Etna.Properties
  ( RibbonArgs(..)
  , FuseArgs(..)
  , AlterAnnArgs(..)
  , RtwArgs(..)
  , DocSpec(..)
  )

------------------------------------------------------------------------------
-- Same shape as the QuickCheck generator: a recursive Doc spec built
-- from leaves (text/char/lines) and constructors (cat/group/nest/...).
-- We use Hedgehog's @recursive@ helper for size control.
------------------------------------------------------------------------------

genShortText :: Gen T.Text
genShortText =
  Gen.text (Range.linear 1 3) (Gen.element alphaPool)
  where
    alphaPool =
         ['a' .. 'z']
      ++ ['A' .. 'Z']
      ++ ['0' .. '9']
      ++ "_-.,;:!?@#$%^&*()[]{}|+=`~"

genAnn :: Gen Char
genAnn = Gen.element ['A' .. 'Z']

genDocSpec :: Gen (DocSpec Char)
genDocSpec =
  Gen.recursive Gen.choice
    -- Non-recursive (leaf) generators
    [ DText <$> genShortText
    , DChar <$> Gen.element ['a' .. 'z']
    , pure DEmpty
    , pure DLine
    , pure DSoftLine
    , pure DSoftLine'
    , pure DHardLine
    ]
    -- Recursive generators
    [ Gen.subterm2 genDocSpec genDocSpec DCat
    , Gen.subtermM genDocSpec (\x -> pure (DGroup x))
    , Gen.subtermM genDocSpec (\x -> pure (DAlign x))
    , Gen.subtermM genDocSpec (\x -> do
          i <- Gen.int (Range.linear 0 4)
          pure (DNest i x))
    , Gen.subtermM genDocSpec (\x -> do
          a <- genAnn
          pure (DAnnotate a x))
    , DHSep <$> Gen.list (Range.linear 0 4) genDocSpec
    , DVSep <$> Gen.list (Range.linear 0 4) genDocSpec
    ]

-- | DocSpec that always contains at least one annotation node.
genAnnotatedDocSpec :: Gen (DocSpec Char)
genAnnotatedDocSpec = do
  ann   <- genAnn
  inner <- genDocSpec
  pure (DAnnotate ann inner)

------------------------------------------------------------------------------
-- Variant 1
------------------------------------------------------------------------------

gen_ribbon_width_floor :: Gen RibbonArgs
gen_ribbon_width_floor = do
  n     <- Gen.int (Range.linear 1 40)
  fracN <- Gen.int (Range.linear 1 10)
  l     <- genShortText
  r     <- genShortText
  pure (RibbonArgs n fracN l r)

------------------------------------------------------------------------------
-- Variant 2
------------------------------------------------------------------------------

gen_fuse_annotated_docs :: Gen FuseArgs
gen_fuse_annotated_docs = FuseArgs <$> genAnnotatedDocSpec

------------------------------------------------------------------------------
-- Variant 3
------------------------------------------------------------------------------

gen_alter_annotations_balanced :: Gen AlterAnnArgs
gen_alter_annotations_balanced = AlterAnnArgs <$> genAnnotatedDocSpec

------------------------------------------------------------------------------
-- Variant 4
------------------------------------------------------------------------------

gen_rtw_indent_blank_lines :: Gen RtwArgs
gen_rtw_indent_blank_lines = do
  is <- Gen.list (Range.linear 2 6) (Gen.int (Range.linear 0 8))
  pure (RtwArgs is)
