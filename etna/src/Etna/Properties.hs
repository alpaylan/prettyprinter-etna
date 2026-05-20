{-# LANGUAGE OverloadedStrings #-}
{-# LANGUAGE ScopedTypeVariables #-}
module Etna.Properties where

import qualified Data.Text as T
import           Prettyprinter
import           Prettyprinter.Internal
                   ( Doc(Empty)
                   , SimpleDocStream(..)
                   , alterAnnotationsS
                   , removeTrailingWhitespace
                   )
import           Prettyprinter.Render.Util.StackMachine (renderSimplyDecorated)

import Etna.Result

------------------------------------------------------------------------------
-- A small Doc-shaped AST that all four PBT frameworks can build and `show`.
-- We keep it independent of the framework-specific Arbitrary machinery so
-- QuickCheck/Hedgehog/Falsify/SmallCheck can each produce one with their
-- own combinators and the same on-the-wire data structure.
--
-- 'DocSpec a' is interpreted to 'Doc a' via 'toDoc'.  The leaves carry
-- 'Text' literals, the constructors mirror common library combinators
-- (vsep/hsep/align/nest/group/annotate/(<>)/softline/line/...).
------------------------------------------------------------------------------

data DocSpec a
  = DEmpty
  | DText !T.Text
  | DChar !Char
  | DLine
  | DSoftLine
  | DSoftLine'
  | DHardLine
  | DCat   !(DocSpec a) !(DocSpec a)
  | DHSep  ![DocSpec a]
  | DVSep  ![DocSpec a]
  | DGroup !(DocSpec a)
  | DAlign !(DocSpec a)
  | DNest  !Int !(DocSpec a)
  | DAnnotate !a !(DocSpec a)
  deriving (Eq, Show)

toDoc :: DocSpec a -> Doc a
toDoc d0 = case d0 of
  DEmpty       -> emptyDoc
  DText t      -> pretty t
  DChar c      -> pretty c
  DLine        -> line
  DSoftLine    -> softline
  DSoftLine'   -> softline'
  DHardLine    -> hardline
  DCat x y     -> toDoc x <> toDoc y
  DHSep xs     -> hsep (map toDoc xs)
  DVSep xs     -> vsep (map toDoc xs)
  DGroup x     -> group (toDoc x)
  DAlign x     -> align (toDoc x)
  DNest i x    -> nest i (toDoc x)
  DAnnotate a x -> annotate a (toDoc x)

------------------------------------------------------------------------------
-- Variant 1: ribbon_width_round_d4cd9e1f_1
-- "Compute ribbon width with floor instead of round"
--
-- The bug rounds @lineLength * ribbonFraction@ instead of flooring it,
-- so for half-integer products the ribbon is one column wider than it
-- should be.  We probe with a doc that contains a 'softline'' between
-- two short pieces; whether it breaks tells us whether the engine
-- thought there was room left in the ribbon.
--
-- Widened: we generate (a) an arbitrary @lineLength@ in 1..40, (b) a
-- ribbon fraction in {0.1, 0.2, ..., 1.0} (rationals over 10 to keep
-- the search space simple and to land on half-integer products), and
-- (c) a small Doc made by attaching a 'softline'' between two random
-- short strings.  We then compare the actual layout to the expected
-- layout computed from the floor-based ribbon.
------------------------------------------------------------------------------

data RibbonArgs = RibbonArgs
  { ribbonLineLen :: !Int
    -- ^ page width @n@ (the @lineLength@ argument)
  , ribbonFracN   :: !Int
    -- ^ ribbon fraction numerator over 10 (so f = n / 10)
  , ribbonLeft    :: !T.Text
    -- ^ left text fragment (length 1..3)
  , ribbonRight   :: !T.Text
    -- ^ right text fragment (length 1..3)
  } deriving (Eq, Show)

ribbonProbeDoc :: T.Text -> T.Text -> Doc ()
ribbonProbeDoc l r = pretty l <> softline' <> pretty r

-- | Property: rendering @left <> softline' <> right@ under
-- @AvailablePerLine n (fracN/10)@ must produce the layout consistent
-- with @ribbonWidth = floor (n * f)@.  If the floor-ribbon is wide
-- enough to keep both fragments on the same line we expect the flat
-- layout, otherwise the soft line breaks.
property_ribbon_width_floor :: RibbonArgs -> PropertyResult
property_ribbon_width_floor (RibbonArgs n fracN l r)
  | n < 1 || n > 40 = Discard
  | fracN < 1 || fracN > 10 = Discard
  | T.null l || T.null r    = Discard
  | T.length l > 3 || T.length r > 3 = Discard
  | T.any badChar l || T.any badChar r = Discard
  | otherwise =
      let f       = fromIntegral fracN / 10 :: Double
          ribbon  = max 0 (min n (floor (fromIntegral n * f)))
          -- After rendering "left", current column = length l (= lineIndent 0).
          -- A flat layout fits iff length l + length r <= min n ribbon.
          flatFits = T.length l + T.length r <= min n ribbon
          breaks   = not flatFits
          doc     = ribbonProbeDoc l r
          sdoc    = layoutPretty (LayoutOptions (AvailablePerLine n f)) doc
          expected :: SimpleDocStream ()
          expected
            | breaks    = renderText l (SLine 0 (renderText r SEmpty))
            | otherwise = renderText l (renderText r SEmpty)
      in if eqStream sdoc expected
            then Pass
            else Fail $
                   "n=" ++ show n
                ++ ", fracN=" ++ show fracN
                ++ ", l=" ++ show l
                ++ ", r=" ++ show r
                ++ ": expected " ++ show expected
                ++ ", got " ++ show sdoc
  where
    badChar c = c < ' ' || c > '~' || c == ' '

-- | Render a text literal as a single 'SChar' chain (the engine emits
-- 'SChar' for length-1 strings and 'SText' otherwise; we mirror that).
renderText :: T.Text -> SimpleDocStream () -> SimpleDocStream ()
renderText t rest
  | T.length t == 1 = SChar (T.head t) rest
  | otherwise       = SText (T.length t) t rest

-- | Compare two 'SimpleDocStream's by structure (we never mention
-- annotations here so a polymorphic Eq is enough).
eqStream :: SimpleDocStream a -> SimpleDocStream b -> Bool
eqStream SEmpty SEmpty = True
eqStream SFail  SFail  = True
eqStream (SChar c1 r1) (SChar c2 r2) = c1 == c2 && eqStream r1 r2
eqStream (SText l1 t1 r1) (SText l2 t2 r2) =
    l1 == l2 && t1 == t2 && eqStream r1 r2
eqStream (SLine i1 r1) (SLine i2 r2) = i1 == i2 && eqStream r1 r2
eqStream _ _ = False

------------------------------------------------------------------------------
-- Variant 2: fuse_annotated_drops_content_b2c0a91e_1
-- "Fix fusion of annotated documents"
--
-- The bug rewrites @Annotated _ Empty@ to plain @Empty@ during fuse,
-- so any annotation around a doc that fuses to Empty disappears in
-- the output of 'renderSimplyDecorated'.
--
-- Widened: we generate an arbitrary 'DocSpec' with annotations and
-- check that 'fuse Shallow' and 'fuse Deep' produce the same tagged
-- rendering as the un-fused doc.
------------------------------------------------------------------------------

newtype FuseArgs = FuseArgs { fuseSpec :: DocSpec Char }
  deriving (Eq, Show)

renderTagged :: Doc Char -> T.Text
renderTagged =
  renderSimplyDecorated id
                        (\c -> T.pack ['<', c, '>'])
                        (\c -> T.pack ['<', '/', c, '>'])
  . layoutPretty defaultLayoutOptions

property_fuse_annotated_docs :: FuseArgs -> PropertyResult
property_fuse_annotated_docs (FuseArgs spec)
  | not (specAnnotated spec) = Discard
  | not (specValid spec)     = Discard
  | otherwise =
      let doc       = toDoc spec
          original  = renderTagged doc
          fused     = renderTagged (fuse Shallow doc)
          fusedDeep = renderTagged (fuse Deep doc)
      in if original == fused && original == fusedDeep
            then Pass
            else Fail $
                   "spec=" ++ show spec
                ++ "; original=" ++ show original
                ++ "; fuseShallow=" ++ show fused
                ++ "; fuseDeep=" ++ show fusedDeep

-- | Whether the spec contains at least one annotation node anywhere.
specAnnotated :: DocSpec a -> Bool
specAnnotated = go
  where
    go DEmpty           = False
    go DText{}          = False
    go DChar{}          = False
    go DLine            = False
    go DSoftLine        = False
    go DSoftLine'       = False
    go DHardLine        = False
    go (DCat a b)       = go a || go b
    go (DHSep xs)       = any go xs
    go (DVSep xs)       = any go xs
    go (DGroup x)       = go x
    go (DAlign x)       = go x
    go (DNest _ x)      = go x
    go (DAnnotate _ _)  = True

-- | Reject specs whose annotations or text would confuse the
-- ad-hoc tagged renderer (we use 'A'..'Z' for annotation tags and
-- printable ASCII without '<', '>', '/' for text).
specValid :: DocSpec Char -> Bool
specValid = go
  where
    go (DAnnotate c x) = annValid c && go x
    go DEmpty          = True
    go (DText t)       = T.all textChar t
    go (DChar c)       = textChar c
    go DLine           = True
    go DSoftLine       = True
    go DSoftLine'      = True
    go DHardLine       = True
    go (DCat a b)      = go a && go b
    go (DHSep xs)      = all go xs
    go (DVSep xs)      = all go xs
    go (DGroup x)      = go x
    go (DAlign x)      = go x
    go (DNest _ x)     = go x
    textChar c = c >= ' ' && c <= '~' && c /= '<' && c /= '>' && c /= '/'

annValid :: Char -> Bool
annValid c = c >= 'A' && c <= 'Z'

------------------------------------------------------------------------------
-- Variant 3: alter_annotations_unbalanced_a3fc77b1_1
-- "Fix alterAnnotationsS removing only pushes, but not pops"
--
-- The bug drops 'SAnnPush' frames whose annotation maps to 'Nothing'
-- but keeps the matching 'SAnnPop'.  On any pop with an empty stack
-- the engine raises 'panicPeekedEmpty'.
--
-- Widened: we generate an arbitrary annotated 'DocSpec', layout it,
-- strip *all* annotations via @alterAnnotationsS (const Nothing)@,
-- and check the result contains no push/pop and matches a hand-stripped
-- oracle.
------------------------------------------------------------------------------

newtype AlterAnnArgs = AlterAnnArgs { alterSpec :: DocSpec Char }
  deriving (Eq, Show)

property_alter_annotations_balanced :: AlterAnnArgs -> PropertyResult
property_alter_annotations_balanced (AlterAnnArgs spec)
  | not (specAnnotated spec) = Discard
  | not (specValid spec)     = Discard
  | otherwise =
      let doc      = toDoc spec
          layouted = layoutSmart defaultLayoutOptions doc
          stripped = alterAnnotationsS (\_ -> Nothing) layouted
                       :: SimpleDocStream ()
          oracle   = stripAnnotations layouted
      in if eqStream stripped oracle
           then Pass
           else Fail $
                  "spec=" ++ show spec
               ++ "; expected " ++ show oracle
               ++ ", got " ++ show stripped

-- | Reference implementation: drop every push and pop frame.
stripAnnotations :: SimpleDocStream a -> SimpleDocStream ()
stripAnnotations s0 = case s0 of
  SFail        -> SFail
  SEmpty       -> SEmpty
  SChar c r    -> SChar c (stripAnnotations r)
  SText l t r  -> SText l t (stripAnnotations r)
  SLine i r    -> SLine i (stripAnnotations r)
  SAnnPush _ r -> stripAnnotations r
  SAnnPop r    -> stripAnnotations r

------------------------------------------------------------------------------
-- Variant 4: rtw_indent_carries_to_blank_e7d52f8a_1
-- "removeTrailingWhitespace: drop indentation on intermediate blank lines"
--
-- The bug propagates the original indentation onto every intermediate
-- empty 'SLine' produced by 'removeTrailingWhitespace' from a run of
-- blank lines.  After the fix, all but the last intermediate indent
-- is rewritten to 0.
--
-- Widened: we generate an arbitrary list of indents (length 2..6) and
-- build the stream
--   @SLine i_1 (SLine i_2 (... (SLine i_k (SChar 'x' SEmpty))))@
-- Calling 'removeTrailingWhitespace' on it must zero out every
-- intermediate indent.
------------------------------------------------------------------------------

data RtwArgs = RtwArgs
  { rtwIndents :: ![Int]
  } deriving (Eq, Show)

property_rtw_indent_blank_lines :: RtwArgs -> PropertyResult
property_rtw_indent_blank_lines (RtwArgs is)
  | length is < 2  = Discard
  | length is > 6  = Discard
  | any (\i -> i < 0 || i > 8) is = Discard
  | otherwise =
      let sdoc :: SimpleDocStream ()
          sdoc = foldr SLine (SChar 'x' SEmpty) is
          -- All but the last indent sit on blank lines and must be 0.
          expected :: SimpleDocStream ()
          expected = foldr SLine (SChar 'x' SEmpty) (zeroLeading is)
          actual   = removeTrailingWhitespace sdoc
      in if eqStream actual expected
           then Pass
           else Fail $
                  "indents=" ++ show is
               ++ "; expected " ++ show expected
               ++ ", got " ++ show actual
  where
    -- Replace every element except the last with 0.
    zeroLeading []     = []
    zeroLeading [x]    = [x]
    zeroLeading (_:xs) = 0 : zeroLeading xs

-- Backwards-compat constructor used by the witness file.  We accept the
-- legacy two-argument shape.
mkRtwArgs2 :: Int -> Int -> RtwArgs
mkRtwArgs2 i1 i2 = RtwArgs [i1, i2]

-- Backwards-compat constructor for the witness file.  Wraps a single
-- annotation char into a one-leaf annotated spec so the witness keeps
-- the same observable behaviour.
mkFuseArgsChar :: Char -> FuseArgs
mkFuseArgsChar c = FuseArgs (DAnnotate c DEmpty)

mkAlterAnnArgsChar :: Char -> AlterAnnArgs
mkAlterAnnArgsChar c = AlterAnnArgs (DAnnotate c (DChar 'x'))

mkRibbonArgs :: Int -> RibbonArgs
mkRibbonArgs n = RibbonArgs n 5 (T.pack "a") (T.pack "b")
