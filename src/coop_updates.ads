with Sparrow; use Sparrow;

package Coop_Updates is

   CHECK_EVERY : constant Duration := 6.0 * 3_600.0;
   FIRST_CHECK : constant Duration := 60.0;
   MAX_IMAGES  : constant := 64;
   MAX_TRACK   : constant := 128;

   type Image_Pin is record
         Image   : Str_Unbound;
         Digest  : Str_Unbound;
         Tracked : Str_Unbound;
      end record;

   function Pin_Of (Content : Str) return Image_Pin;

   type Advice_Kind is (Nothing_To_Say, Not_Pinned, Newer_Image);

   type Advice is record
         Kind    : Advice_Kind := Nothing_To_Say;
         Tracked : Str_Unbound;
         Latest  : Str_Unbound;
         Version : Str_Unbound;
      end record;

   function Advise      (Content : Str) return Advice;
   function Checked_Ago                 return Str;

   procedure Stop;

end;
