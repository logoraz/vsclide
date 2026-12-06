(defpackage :clide/sexp/paredit
  (:use :cl)
  (:import-from :clide/sexp/node
                #:node-kind
                #:node-start
                #:node-end
                #:node-children)
  (:import-from :clide/sexp/dialect
                #:*dialect*
                #:default-dialect
                #:scan-text)
  ;; Editing
  (:export #:paredit-edit
           #:paredit-operations
           #:apply-edits)
  ;; The hooks of a dialect
  (:export #:skipped-kind
           #:delimiters)
  (:documentation "Structural editing of Lisp text, as paredit does it.

PAREDIT-EDIT answers an operation such as slurping or splicing with
the edits to make and where the cursor goes, from the text and the
cursor alone.  The text is read by the scanner of its dialect, so
strings, comments, characters and #+ branches are what they are; nothing
is evaluated and no image is asked."))

(in-package :clide/sexp/paredit)


;;; Code:
;;;
;;; An operation reads the text into PARTs, finds the PLACE of the
;;; cursor among them, and answers with edits.  It refuses, saying why,
;;; when it cannot be sure: text the reader could not read lies in the
;;; way, a list is not closed, or the edit would unbalance the text.  A
;;; refusal leaves the text alone.
;;;
;;; Offsets inside are character offsets; the edges, PAREDIT-EDIT and
;;; APPLY-EDITS, count in UTF-16 code units as the editor does.  An
;;; edit is (start end text), the range of the old text it replaces; the
;;; edits of an answer are in order and do not overlap.


;;; Parts

(defstruct (part (:constructor make-part
                     (kind start end children closed &optional opener)))
  "A part of the text: a list or vector (the containers), a string,
a character, any other atom, a quote or other prefix with the form it
quotes in CHILDREN, a feature test (:dispatch) with its two forms, a
comment, or :junk the reader skipped, like a stray parenthesis.  CLOSED
is false for a container or string that the text ends inside.  OPENER
is the text that opens a container, as ( or [ or #(, where it is not the
usual one."
  (kind nil :read-only t)
  (start 0 :read-only t)
  (end 0 :read-only t)
  (children '() :read-only t)
  (closed t :read-only t)
  (opener nil :read-only t))

(defun container-p (part)
  "True when PART is a list or a vector, which holds forms."
  (and (member (part-kind part) '(:list :vector)) t))

(defun unit-p (part)
  "True when PART is a form, that is neither a comment nor junk."
  (not (member (part-kind part) '(:comment :junk))))

(defun opener-of (part)
  "Return the text that opens PART: ( or [ or #( or \", or \"\" for a
part that holds nothing."
  (or (part-opener part)
      (case (part-kind part)
        (:list "(")
        (:vector "#(")
        (:string "\"")
        (t ""))))

(defun closer-of (part)
  "Return the text that closes PART, as ) or ] or \"."
  (let ((opener (opener-of part)))
    (cond ((eq (part-kind part) :string) "\"")
          ((and (plusp (length opener))
                (char= (char opener (1- (length opener))) #\[))
           "]")
          (t ")"))))

(defun open-length (part)
  "Return the length of what opens PART: ( or [ or #( or \"."
  (length (opener-of part)))

(defun content-start (part)
  "Return where what PART holds starts, after its opening."
  (+ (part-start part) (open-length part)))

(defun content-end (part)
  "Return where what PART holds ends, before its closing if any."
  (if (part-closed part)
      (1- (part-end part))
      (part-end part)))

(defun elements (parts)
  "Return the forms among PARTS."
  (remove-if-not #'unit-p parts))


;;; Reading

(defstruct (ctx (:constructor make-ctx
                    (text roots comments covered problems)))
  "A text read: its top-level PARTs, which of its characters are in
comments and which are in any part, and how many problems the reader
met."
  (text "" :read-only t)
  (roots '() :read-only t)
  (comments nil :read-only t)
  (covered nil :read-only t)
  (problems 0 :read-only t))

(defun mark (bits start end)
  "Set the BITS from START to END."
  (fill bits 1 :start (max 0 start) :end (min end (length bits))))

(defun string-closed-p (text start end)
  "True when the string TEXT holds from START to END ends in its own
closing quote."
  (and (> (- end start) 1)
       (char= (char text (1- end)) #\")
       (loop :with i := (1+ start)
             :while (< i (1- end))
             :do (incf i (if (char= (char text i) #\\) 2 1))
             :finally (return (= i (1- end))))))

(defun list-closed-p (text start end children offset minimum closer)
  "True when the container TEXT holds from START to END, at least MINIMUM
long, ends in its own CLOSER, a character, and not one that belongs to
the last of its CHILDREN, whose positions are shifted by OFFSET."
  (and (> (- end start) (1- minimum))
       (char= (char text (1- end)) closer)
       (or (null children)
           (< (part-end (car (last children))) (+ offset end)))))

(defgeneric skipped-kind (dialect node)
  (:documentation "Say what the :skipped NODE of the text is: :comment,
:feature for a #+ or #- form, :reread for a form that a failed one
guards, which is to be read again as it is, or :junk, input the reader
skipped for no good reason, like a stray parenthesis.")
  (:method (dialect node)
    (declare (ignore dialect node))
    :junk))

(defparameter *vector-openers* '("#(" "[" "#u8(" "#vu8(" "#s(")
  "What opens a vector that holds forms; any other is an atom.")

(defun vector-opener (text start end)
  "Return what opens the vector node of TEXT from START to END, if it is
one that holds forms, or NIL."
  (let ((open (position-if (lambda (char) (find char "(["))
                           text :start start :end end)))
    (and open
         (let ((opener (subseq text start (1+ open))))
           (and (member opener *vector-openers* :test #'string=)
                opener)))))

(defun kind-of (node text)
  "Return the kind of part for the reader NODE of TEXT."
  (case (node-kind node)
    (:list :list)
    (:string :string)
    (:character :character)
    (:quote :quote)
    (:dispatch :dispatch)
    (:vector (if (vector-opener text (node-start node) (node-end node))
                 :vector
                 :atom))
    (t :atom)))

(defun convert (node text offset comments)
  "Return the PARTs for the reader NODE of TEXT, shifted by OFFSET into
the whole text.  The characters of comments are set in COMMENTS."
  (let* ((start (node-start node))
         (end (node-end node))
         (skipped (and (eq (node-kind node) :skipped)
                       (skipped-kind *dialect* node))))
    (cond
      ((eq skipped :reread)
       ;; The form a failed #+ or #- guards: read it again, as it is.
       (let ((piece (subseq text start end)))
         (convert-all (scan-text *dialect* piece) piece (+ offset start)
                      comments)))
      (skipped
       (let ((kind (case skipped
                     (:feature :dispatch)
                     (:comment :comment)
                     (t :junk))))
         (when (eq kind :comment)
           (mark comments (+ offset start) (+ offset end)))
         (list (make-part kind (+ offset start) (+ offset end)
                          (and (eq kind :dispatch)
                               (convert-all (node-children node)
                                            text offset comments))
                          t))))
      (t
       (let* ((kind (kind-of node text))
              (opener (case kind
                        (:list (string (char text start)))
                        (:vector (vector-opener text start end))))
              (children (convert-all (node-children node)
                                     text offset comments))
              (closed (case kind
                        ((:list :vector)
                         (list-closed-p text start end children offset
                                        (1+ (length opener))
                                        (if (find #\[ opener) #\] #\))))
                        (:string (string-closed-p text start end))
                        (t t))))
         (list (make-part kind (+ offset start) (+ offset end)
                          children closed opener)))))))

(defun convert-all (nodes text offset comments)
  "Return the PARTs for the reader NODES; see CONVERT."
  (loop :for node :in nodes
        :append (convert node text offset comments)))

(defun read-structure (text)
  "Read TEXT into a CTX."
  (multiple-value-bind (nodes problems) (scan-text *dialect* text)
    (let* ((comments (make-array (length text) :element-type 'bit
                                               :initial-element 0))
           (covered (make-array (length text) :element-type 'bit
                                              :initial-element 0))
           (roots (convert-all nodes text 0 comments)))
      (dolist (root roots)
        (mark covered (part-start root) (part-end root)))
      (make-ctx text roots comments covered (length problems)))))


;;; Looking

(defun whitespace-p (char)
  "True when CHAR is whitespace."
  (and char (member char '(#\Space #\Tab #\Newline #\Return #\Page)) t))

(defgeneric delimiters (dialect)
  (:documentation "Return the characters, besides whitespace, that end a
token in DIALECT, as a string.")
  (:method (dialect)
    (declare (ignore dialect))
    "()\"';`,"))

(defun delimiter-p (char)
  "True when CHAR ends a token."
  (and char (or (whitespace-p char) (find char (delimiters *dialect*)))
       t))

(defun joins-p (left right)
  "True when the characters LEFT and RIGHT, put side by side, would read
as one token."
  (and left right (not (delimiter-p left)) (not (delimiter-p right))))

(defun char-at (text i)
  "Return the character of TEXT at I, or NIL outside it."
  (and (<= 0 i) (< i (length text)) (char text i)))

(defun blank-p (text start end)
  "True when TEXT from START to END is whitespace alone."
  (loop :for i :from start :below end
        :always (whitespace-p (char text i))))

(defun trivia-p (ctx start end)
  "True when the text of CTX from START to END is whitespace and
comments alone."
  (let ((text (ctx-text ctx))
        (comments (ctx-comments ctx)))
    (loop :for i :from start :below end
          :always (or (whitespace-p (char text i))
                      (= 1 (sbit comments i))))))

(defun readable-p (ctx start end)
  "True when everything of the text of CTX from START to END that is not
whitespace belongs to a part, so that nothing the reader lost is there."
  (let ((text (ctx-text ctx))
        (covered (ctx-covered ctx)))
    (loop :for i :from start :below end
          :always (or (whitespace-p (char text i))
                      (= 1 (sbit covered i))))))

(defun refuse (reason)
  "Give up the operation, for REASON."
  (throw 'refused reason))

(defun need-trivia (ctx start end)
  "Refuse unless only whitespace and comments lie from START to END."
  (unless (trivia-p ctx start end)
    (refuse "text the reader could not read is in the way")))

(defun need-readable (ctx start end)
  "Refuse unless the text from START to END is all read."
  (unless (readable-p ctx start end)
    (refuse "text the reader could not read is in the way")))

(defun inside-p (part p)
  "True when position P is inside PART: after its start and before its
end, which a container or string the text ends in includes."
  (and (< (part-start part) p)
       (or (< p (part-end part))
           (and (not (part-closed part))
                (member (part-kind part) '(:list :vector :string))
                t))))

(defun path-at (ctx p)
  "Return the parts P is inside, the outermost first."
  (let ((path '())
        (parts (ctx-roots ctx)))
    (loop
      (let ((hit (find-if (lambda (part) (inside-p part p)) parts)))
        (unless hit
          (return))
        (push hit path)
        (setf parts (part-children hit))))
    (nreverse path)))

(defstruct (place (:constructor make-place
                      (container unit strict sequence outer prefix-ok)))
  "Where the cursor is.  CONTAINER is the list or vector it is in, if
any; UNIT the form that is, with the prefixes it has; STRICT the atom,
string, comment or prefix it is in the middle of, if it is; SEQUENCE the
parts beside it, and OUTER those beside UNIT.  PREFIX-OK is true when
the container ends its unit, so that its prefixes can move with it."
  container unit strict sequence outer prefix-ok)

(defun place-at (ctx p)
  "Return the PLACE of position P in CTX."
  (let* ((path (path-at ctx p))
         (index (position-if
                 (lambda (part)
                   (and (container-p part)
                        (<= (content-start part) p (content-end part))))
                 path
                 :from-end t))
         (container (and index (nth index path)))
         (above (and index (subseq path 0 index)))
         (outside (position-if #'container-p above :from-end t))
         (outer (and outside (nth outside above)))
         (wrappers (if outside (nthcdr (1+ outside) above) above))
         (chain (append wrappers (and container (list container)))))
    (make-place container
                (or (first wrappers) container)
                (if index (nth (1+ index) path) (first path))
                (if container (part-children container) (ctx-roots ctx))
                (if outer (part-children outer) (ctx-roots ctx))
                (loop :for (wrapper next) :on chain
                      :while next
                      :always (eq next (car (last (elements
                                                   (part-children
                                                    wrapper)))))))))

(defun next-element (parts p)
  "Return the first form of PARTS that starts at or after P."
  (find-if (lambda (part) (and (unit-p part) (>= (part-start part) p)))
           parts))

(defun previous-element (parts p)
  "Return the last form of PARTS that ends at or before P."
  (find-if (lambda (part) (and (unit-p part) (<= (part-end part) p)))
           parts
           :from-end t))

(defun inner-container (part which)
  "Return the container in PART, PART itself or the first (WHICH is
:first) or last of those it holds, or NIL."
  (if (container-p part)
      part
      (let ((children (elements (part-children part))))
        (loop :for child :in (if (eq which :first)
                                 children
                                 (reverse children))
              :for found := (inner-container child which)
              :when found :return found))))

(defun part-text (ctx part)
  "Return the text of PART."
  (subseq (ctx-text ctx) (part-start part) (part-end part)))

(defun prefix-and-opening (ctx place)
  "Return the text from the start of the unit of the container of PLACE
to the end of what opens the container: its prefixes and its opening."
  (let ((container (place-container place)))
    (subseq (ctx-text ctx)
            (part-start (place-unit place))
            (content-start container))))


;;; Edits

(defvar *operations* (make-hash-table :test #'equal)
  "The operations by name.")

(defvar *operation-names* '()
  "The names of the operations, in the order they were defined.")

(defun register-operation (name function)
  "Make FUNCTION the operation NAME."
  (unless (gethash name *operations*)
    (setf *operation-names* (append *operation-names* (list name))))
  (setf (gethash name *operations*) function))

(defmacro define-operation (name (ctx from to) docstring &body body)
  "Define the operation NAME, a function of the read text CTX and the
selection FROM to TO.  It returns the edits, and where the selection
goes in the text they make."
  (let ((function (intern (string-upcase (format nil "OP-~a" name)))))
    `(progn
       (defun ,function (,ctx ,from ,to)
         ,docstring
         (declare (ignorable ,ctx ,from ,to))
         ,@body)
       (register-operation ,name ',function))))

(defun paredit-operations ()
  "Return the names of the operations."
  (copy-list *operation-names*))

(defun move (position &optional (end position))
  "Answer that the selection becomes POSITION to END, with no edits."
  (values nil position end))

(defun insert (position text)
  "Return the edit that puts TEXT at POSITION."
  (list position position text))

(defun delete-range (start end)
  "Return the edit that deletes from START to END."
  (list start end ""))

(defun replace-range (start end text)
  "Return the edit that replaces from START to END with TEXT."
  (list start end text))

(defun new-position (edits p)
  "Return where the old position P lies after EDITS: edits before it
move it, one that covers it puts it at the start of what it writes, and
an insertion at P leaves it before the new text."
  (let ((delta 0))
    (dolist (edit edits)
      (destructuring-bind (start end text) edit
        (cond ((and (= start end) (= start p))
               (return))
              ((<= end p)
               (incf delta (- (length text) (- end start))))
              ((< start p)
               (return-from new-position (+ start delta)))
              (t
               (return)))))
    (+ p delta)))

(defun edited (edits p &optional (q p))
  "Answer EDITS, and that the selection becomes the old positions P to
Q, where they are after the edits."
  (values edits (new-position edits p) (new-position edits q)))

(defun splice-text (text edits)
  "Return TEXT with the EDITS, in character offsets, made."
  (let ((out (make-string-output-stream))
        (at 0))
    (dolist (edit edits)
      (destructuring-bind (start end replacement) edit
        (write-string text out :start at :end start)
        (write-string replacement out)
        (setf at end)))
    (write-string text out :start at)
    (get-output-stream-string out)))

(defun unit-offsets (text)
  "Return two functions: from a character offset in TEXT to the offset
in UTF-16 code units, which the editor counts in, and back.  A unit
offset inside a pair goes to the character the pair is."
  (if (notany (lambda (char) (> (char-code char) #xffff)) text)
      (values #'identity #'identity)
      (let* ((length (length text))
             (table (make-array (1+ length)))
             (units 0))
        (dotimes (i length)
          (setf (aref table i) units)
          (incf units (if (> (char-code (char text i)) #xffff) 2 1)))
        (setf (aref table length) units)
        (values (lambda (offset) (aref table offset))
                (lambda (offset)
                  (let ((low 0)
                        (high length))
                    (loop :while (< low high)
                          :do (let ((middle (ceiling (+ low high) 2)))
                                (if (<= (aref table middle) offset)
                                    (setf low middle)
                                    (setf high (1- middle)))))
                    low))))))

(defun apply-edits (text edits)
  "Return TEXT with EDITS made, as paredit-edit gives them, in UTF-16
code units."
  (let ((to-chars (nth-value 1 (unit-offsets text))))
    (splice-text text
                 (loop :for (start end replacement) :in edits
                       :collect (list (funcall to-chars start)
                                      (funcall to-chars end)
                                      replacement)))))

(defun sound-edits-p (text edits)
  "True when EDITS lie in TEXT, in order, apart."
  (let ((at 0))
    (loop :for (start end nil) :in edits
          :always (and (<= at start end (length text))
                       (setf at end)))))

(defun paredit-edit (text operation start end
                     &key (dialect (default-dialect)))
  "Do OPERATION, a name from PAREDIT-OPERATIONS, at the selection START
to END of TEXT, offsets in UTF-16 code units, TEXT being written in
DIALECT.  Return the edits to make and the selection after them, as a
list of the start and the end; or NIL, NIL and the reason when the
operation cannot be done.  The edits are lists of a start, an end and
the text to put there, in order."
  (let ((function (gethash operation *operations*))
        (*dialect* dialect))
    (unless function
      (return-from paredit-edit
        (values nil nil (format nil "No operation ~a." operation))))
    (multiple-value-bind (to-units to-chars) (unit-offsets text)
      (let* ((from (funcall to-chars (min start end)))
             (to (funcall to-chars (max start end)))
             (ctx (read-structure text))
             (reason
               (catch 'refused
                 (multiple-value-bind (edits a b)
                     (funcall function ctx from to)
                   (unless (sound-edits-p text edits)
                     (refuse "the edits are not sound"))
                   (let ((new (splice-text text edits)))
                     (when (and edits
                                (> (ctx-problems (read-structure new))
                                   (ctx-problems ctx)))
                       (refuse "the text would be left unbalanced"))
                     (let ((units (if edits
                                      (unit-offsets new)
                                      to-units)))
                       (return-from paredit-edit
                         (values (loop :for (s e replacement) :in edits
                                       :collect (list (funcall to-units s)
                                                      (funcall to-units e)
                                                      replacement))
                                 (list (funcall units a)
                                       (funcall units b))))))))))
        (values nil nil reason)))))


;;; Prelude

(defun point-only (from to)
  "Refuse when the selection FROM to TO is not empty."
  (unless (= from to)
    (refuse "there is a selection")))

(defun enclosing (place)
  "Return the container of PLACE, or refuse."
  (or (place-container place)
      (refuse "the cursor is not in a list")))

(defun closed-container (place)
  "Return the container of PLACE, or refuse when it is not closed."
  (let ((container (enclosing place)))
    (unless (part-closed container)
      (refuse "the list is not closed"))
    container))

(defun need-prefix-ok (place)
  "Refuse unless the container of PLACE ends its unit."
  (unless (place-prefix-ok place)
    (refuse "a reader macro is attached to the list")))

(defun need-no-selection-in-atom (place)
  "Refuse when the cursor of PLACE is in the middle of an atom."
  (when (place-strict place)
    (refuse "the cursor is in the middle of a token")))


;;; Moving

(define-operation "forward-sexp" (ctx from to)
  "Move to the end of the form after the cursor, or the one it is in."
  (let* ((place (place-at ctx to))
         (strict (place-strict place)))
    (if (and strict (not (eq (part-kind strict) :comment)))
        (move (part-end strict))
        (let ((next (next-element (place-sequence place) to)))
          (unless next
            (refuse "no form after the cursor"))
          (need-readable ctx to (part-start next))
          (move (part-end next))))))

(define-operation "backward-sexp" (ctx from to)
  "Move to the start of the form before the cursor, or the one it is in."
  (let* ((place (place-at ctx from))
         (strict (place-strict place)))
    (if (and strict (not (eq (part-kind strict) :comment)))
        (move (part-start strict))
        (let ((previous (previous-element (place-sequence place) from)))
          (unless previous
            (refuse "no form before the cursor"))
          (need-readable ctx (part-end previous) from)
          (move (part-start previous))))))

(define-operation "forward-up" (ctx from to)
  "Move out of the list the cursor is in, past its end."
  (move (part-end (enclosing (place-at ctx to)))))

(define-operation "backward-up" (ctx from to)
  "Move out of the list the cursor is in, to its start."
  (move (part-start (enclosing (place-at ctx from)))))

(define-operation "forward-down" (ctx from to)
  "Move into the next list after the cursor, to its start."
  (let ((place (place-at ctx to)))
    (dolist (element (elements (place-sequence place)))
      (when (>= (part-start element) to)
        (let ((container (inner-container element :first)))
          (when container
            (need-readable ctx to (part-start container))
            (return-from op-forward-down
              (move (content-start container)))))))
    (refuse "no list after the cursor")))

(define-operation "backward-down" (ctx from to)
  "Move into the last list before the cursor, to its end."
  (let ((place (place-at ctx from)))
    (dolist (element (reverse (elements (place-sequence place))))
      (when (<= (part-end element) from)
        (let ((container (inner-container element :last)))
          (when container
            (need-readable ctx (part-end container) from)
            (return-from op-backward-down
              (move (content-end container)))))))
    (refuse "no list before the cursor")))

(defun candidate-ranges (parts from to)
  "Return the ranges, as (start . end), around FROM to TO that PARTS and
what they hold make: forms, and what lists hold."
  (loop :for part :in parts
        :when (and (unit-p part)
                   (<= (part-start part) from)
                   (<= to (part-end part)))
          :append (append
                   (list (cons (part-start part) (part-end part)))
                   (and (container-p part)
                        (<= (content-start part) from)
                        (<= to (content-end part))
                        (list (cons (content-start part)
                                    (content-end part))))
                   (candidate-ranges (part-children part) from to))))

(define-operation "expand-selection" (ctx from to)
  "Select the form at the cursor, and then what holds it, step by step."
  (let* ((place (place-at ctx from))
         (sequence (place-sequence place))
         (next (next-element sequence from))
         (previous (previous-element sequence from))
         (ranges (candidate-ranges (ctx-roots ctx) from to)))
    (when (and (= from to)
               (not (place-strict place))
               (not (and next (= (part-start next) from)))
               (not (and previous (= (part-end previous) from))))
      (let ((near (or next previous)))
        (when near
          (return-from op-expand-selection
            (move (part-start near) (part-end near))))))
    (let ((best nil))
      (dolist (range ranges)
        (when (and (<= (car range) from)
                   (<= to (cdr range))
                   (not (and (= (car range) from) (= (cdr range) to)))
                   (or (null best)
                       (< (- (cdr range) (car range))
                          (- (cdr best) (car best)))
                       (and (= (- (cdr range) (car range))
                               (- (cdr best) (car best)))
                            (= (car range) from)
                            (/= (car best) from))))
          (setf best range)))
      (unless best
        (refuse "nothing larger to select"))
      (move (car best) (cdr best)))))


;;; Moving the edges of a list

(define-operation "slurp-forward" (ctx from to)
  "Move the closing parenthesis of the list over the form after it."
  (point-only from to)
  (let* ((place (place-at ctx from))
         (container (closed-container place))
         (unit (place-unit place))
         (next (next-element (place-outer place) (part-end unit)))
         (text (ctx-text ctx)))
    (need-prefix-ok place)
    (unless next
      (refuse "no form to slurp"))
    (need-trivia ctx (part-end unit) (part-start next))
    (edited
     (if (and (null (elements (part-children container)))
              (blank-p text (content-start container)
                       (1- (part-end container)))
              (blank-p text (part-end unit) (part-start next)))
         (list (delete-range (content-start container) (part-start next))
               (insert (part-end next) (closer-of container)))
         (list (if (= (part-start next) (part-end unit))
                   (replace-range (1- (part-end container))
                                  (part-end container) " ")
                   (delete-range (1- (part-end container))
                                 (part-end container)))
               (insert (part-end next) (closer-of container))))
     from)))

(define-operation "slurp-backward" (ctx from to)
  "Move the opening parenthesis of the list over the form before it."
  (point-only from to)
  (let* ((place (place-at ctx from))
         (container (closed-container place))
         (unit (place-unit place))
         (previous (previous-element (place-outer place)
                                     (part-start unit)))
         (text (ctx-text ctx)))
    (need-prefix-ok place)
    (unless previous
      (refuse "no form to slurp"))
    (need-trivia ctx (part-end previous) (part-start unit))
    (let ((moved (prefix-and-opening ctx place)))
      (edited
       (if (and (null (elements (part-children container)))
                (blank-p text (content-start container)
                         (1- (part-end container)))
                (blank-p text (part-end previous) (part-start unit)))
           (list (insert (part-start previous) moved)
                 (delete-range (part-end previous)
                               (1- (part-end container))))
           (list (insert (part-start previous) moved)
                 (if (= (part-end previous) (part-start unit))
                     (replace-range (part-start unit)
                                    (content-start container) " ")
                     (delete-range (part-start unit)
                                   (content-start container)))))
       from))))

(define-operation "barf-forward" (ctx from to)
  "Move the closing parenthesis of the list back over its last form."
  (point-only from to)
  (let* ((place (place-at ctx from))
         (container (closed-container place))
         (forms (elements (part-children container)))
         (last (car (last forms)))
         (before (car (last forms 2)))
         (text (ctx-text ctx)))
    (unless forms
      (refuse "the list is empty"))
    (let ((position (if (eq before last)
                        (content-start container)
                        (part-end before))))
      (need-trivia ctx position (part-start last))
      (need-trivia ctx (part-end last) (1- (part-end container)))
      (edited
       (list (insert position (if (= position (part-start last))
                                  (concatenate 'string (closer-of container)
                                               " ")
                                  (closer-of container)))
             (delete-range (if (blank-p text (part-end last)
                                        (1- (part-end container)))
                               (part-end last)
                               (1- (part-end container)))
                           (part-end container)))
       from))))

(define-operation "barf-backward" (ctx from to)
  "Move the opening parenthesis of the list forward over its first form."
  (point-only from to)
  (let* ((place (place-at ctx from))
         (container (closed-container place))
         (forms (elements (part-children container)))
         (first (first forms))
         (second (second forms))
         (text (ctx-text ctx)))
    (need-prefix-ok place)
    (unless forms
      (refuse "the list is empty"))
    (let ((gap-end (if second
                       (part-start second)
                       (content-end container)))
          (moved (prefix-and-opening ctx place)))
      (need-trivia ctx (content-start container) (part-start first))
      (need-trivia ctx (part-end first) gap-end)
      (edited
       (list (delete-range (part-start (place-unit place))
                           (part-start first))
             (if (and (blank-p text (part-end first) gap-end)
                      (not (find #\Newline text :start (part-end first)
                                                :end gap-end)))
                 (replace-range (part-end first) gap-end
                                (concatenate 'string " " moved))
                 (insert (part-end first)
                         (concatenate 'string " " moved))))
       from))))


;;; Taking a list apart

(define-operation "splice" (ctx from to)
  "Remove the parentheses of the list the cursor is in."
  (point-only from to)
  (let* ((place (place-at ctx from))
         (container (closed-container place))
         (text (ctx-text ctx))
         (start (part-start container))
         (end (part-end container)))
    (edited
     (list (if (joins-p (char-at text (1- start))
                        (char-at text (content-start container)))
               (replace-range start (content-start container) " ")
               (delete-range start (content-start container)))
           (if (joins-p (char-at text (- end 2))
                        (char-at text end))
               (replace-range (1- end) end " ")
               (delete-range (1- end) end)))
     from)))

(define-operation "splice-killing-backward" (ctx from to)
  "Remove the parentheses of the list, and what it holds before the cursor."
  (point-only from to)
  (let* ((place (place-at ctx from))
         (container (closed-container place))
         (next (next-element (place-sequence place) from)))
    (need-no-selection-in-atom place)
    (edited
     (list (delete-range (part-start container)
                         (if next (part-start next) (content-end container)))
           (delete-range (1- (part-end container)) (part-end container)))
     from)))

(define-operation "splice-killing-forward" (ctx from to)
  "Remove the parentheses of the list, and what it holds after the cursor."
  (point-only from to)
  (let* ((place (place-at ctx from))
         (container (closed-container place))
         (previous (previous-element (place-sequence place) from)))
    (need-no-selection-in-atom place)
    (edited
     (list (delete-range (part-start container) (content-start container))
           (delete-range (if previous
                             (part-end previous)
                             (content-start container))
                         (part-end container)))
     from)))

(define-operation "raise" (ctx from to)
  "Replace the list the cursor is in with the form at the cursor."
  (point-only from to)
  (let* ((place (place-at ctx from))
         (container (closed-container place))
         (sequence (place-sequence place))
         (form (or (place-strict place)
                   (next-element sequence from)
                   (previous-element sequence from))))
    (unless (and form (unit-p form))
      (refuse "no form to raise"))
    (let* ((text (ctx-text ctx))
           (start (part-start container))
           (padding (if (joins-p (char-at text (1- start))
                                 (char text (part-start form)))
                        " "
                        ""))
           (raised (part-text ctx form))
           (cursor (+ start (length padding)
                      (max 0 (min (- from (part-start form))
                                  (length raised))))))
      (values (list (replace-range
                     start (part-end container)
                     (concatenate 'string padding raised)))
              cursor
              cursor))))

(defun wrap (ctx from to opening closing)
  "Wrap the form at FROM, or the forms FROM to TO, in OPENING and CLOSING."
  (let* ((place (place-at ctx from))
         (strict (place-strict place))
         (sequence (place-sequence place)))
    (cond
      ((/= from to)
       (let ((first (find from (elements sequence) :key #'part-start))
             (last (find to (elements sequence) :key #'part-end)))
         (unless (and first last (<= (part-start first) (part-start last)))
           (refuse "the selection is not whole forms"))
         (need-readable ctx from to)
         (values (list (insert from opening) (insert to closing))
                 (+ from (length opening))
                 (+ from (length opening)))))
      ((and strict (member (part-kind strict) '(:string :comment)))
       (refuse "the cursor is in a string or a comment"))
      (t
       (let ((target (or strict (next-element sequence from))))
         (if target
             (progn
               (when (not strict)
                 (need-trivia ctx from (part-start target)))
               (values (list (insert (part-start target) opening)
                             (insert (part-end target) closing))
                       (1+ (part-start target))
                       (1+ (part-start target))))
             (values (list (insert from (concatenate 'string
                                                     opening closing)))
                     (1+ from)
                     (1+ from))))))))

(define-operation "wrap-round" (ctx from to)
  "Put the form at the cursor, or the selected forms, in parentheses."
  (wrap ctx from to "(" ")"))

(define-operation "wrap-square" (ctx from to)
  "Put the form at the cursor, or the selected forms, in brackets."
  (wrap ctx from to "[" "]"))

;;; Killing

(defun killed (start end)
  "Answer that the text from START to END is deleted, and the cursor goes
to START."
  (values (list (delete-range start end)) start start))

(define-operation "kill-sexp" (ctx from to)
  "Delete from the cursor to the end of the next form."
  (point-only from to)
  (let* ((place (place-at ctx from))
         (strict (place-strict place)))
    (cond
      ((and strict (eq (part-kind strict) :comment))
       (refuse "the cursor is in a comment"))
      (strict
       (killed from (if (eq (part-kind strict) :string)
                        (content-end strict)
                        (part-end strict))))
      (t
       (let ((next (next-element (place-sequence place) from)))
         (unless next
           (refuse "no form after the cursor"))
         (need-trivia ctx from (part-start next))
         (killed (if (blank-p (ctx-text ctx) from (part-start next))
                     from
                     (part-start next))
                 (part-end next)))))))

(define-operation "backward-kill-sexp" (ctx from to)
  "Delete from the start of the form before the cursor to the cursor."
  (point-only from to)
  (let* ((place (place-at ctx from))
         (strict (place-strict place)))
    (cond
      ((and strict (eq (part-kind strict) :comment))
       (refuse "the cursor is in a comment"))
      (strict
       (killed (if (eq (part-kind strict) :string)
                   (content-start strict)
                   (part-start strict))
               from))
      (t
       (let ((previous (previous-element (place-sequence place) from)))
         (unless previous
           (refuse "no form before the cursor"))
         (need-trivia ctx (part-end previous) from)
         (killed (part-start previous)
                 (if (blank-p (ctx-text ctx) (part-end previous) from)
                     from
                     (part-end previous))))))))

(defun line-end (text p)
  "Return where the line of TEXT that holds P ends."
  (or (position #\Newline text :start p) (length text)))

(defun trimmed-end (ctx part)
  "Return where what PART holds ends, for a string or a comment: before
the closing quote, the newline or the closing of a block comment."
  (let ((text (ctx-text ctx))
        (end (part-end part)))
    (cond ((eq (part-kind part) :string)
           (content-end part))
          ((eql (char-at text (1- end)) #\Newline)
           (1- end))
          ((and (>= (- end (part-start part)) 4)
                (string= "|#" text :start2 (- end 2) :end2 end))
           (- end 2))
          (t end))))

(define-operation "kill-line" (ctx from to)
  "Delete the rest of the line, but not a closing parenthesis, and the
whole of a form that goes on past the line."
  (point-only from to)
  (let* ((text (ctx-text ctx))
         (eol (line-end text from))
         (place (place-at ctx from))
         (strict (place-strict place))
         (container (place-container place)))
    (if (and strict (member (part-kind strict) '(:string :comment)))
        (let ((stop (min eol (trimmed-end ctx strict))))
          (cond ((< from stop)
                 (killed from stop))
                ((and (= from eol)
                      (< from (trimmed-end ctx strict))
                      (< from (length text)))
                 (killed from (1+ from)))
                (t
                 (refuse "nothing to kill"))))
        (let* ((closer (and container
                            (part-closed container)
                            (1- (part-end container))))
               (limit (and closer (<= from closer) (< closer eol) closer))
               (end nil))
          (dolist (part (place-sequence place))
            (when (and (>= (part-start part) from)
                       (< (part-start part) eol)
                       (or (null limit) (< (part-start part) limit)))
              (setf end (max (or end 0)
                             (if (eq (part-kind part) :comment)
                                 (trimmed-end ctx part)
                                 (part-end part))))))
          (when strict
            (setf end (max (or end 0) (part-end strict))))
          (cond (end
                 (need-readable ctx from end)
                 (killed from end))
                (limit
                 (if (< from limit)
                     (killed from limit)
                     (refuse "nothing to kill")))
                ((< from eol)
                 (killed from eol))
                ((< eol (length text))
                 (killed eol (1+ eol)))
                (t
                 (refuse "nothing to kill")))))))


;;; Joining and splitting

(define-operation "join" (ctx from to)
  "Join the two lists, or strings, on either side of the cursor."
  (point-only from to)
  (let* ((place (place-at ctx from))
         (text (ctx-text ctx))
         (left (previous-element (place-sequence place) from))
         (right (next-element (place-sequence place) from)))
    (need-no-selection-in-atom place)
    (unless (and left right
                 (eq (part-kind left) (part-kind right))
                 (member (part-kind left) '(:list :vector :string))
                 (part-closed left)
                 (part-closed right))
      (refuse "there are not two lists, or strings, to join"))
    (need-trivia ctx (part-end left) (part-start right))
    (let ((close (1- (part-end left)))
          (open (part-start right))
          (inner (content-start right)))
      (edited
       (if (and (= (part-end left) (part-start right))
                (not (eq (part-kind left) :string))
                (joins-p (char-at text (1- close)) (char-at text inner)))
           (list (replace-range close inner " "))
           (list (delete-range close (part-end left))
                 (delete-range open inner)))
       from))))

(define-operation "split" (ctx from to)
  "Split the list, or the string, the cursor is in, in two."
  (point-only from to)
  (let* ((place (place-at ctx from))
         (strict (place-strict place)))
    (cond
      ((and strict (eq (part-kind strict) :string))
       (values (list (insert from "\" \"")) (1+ from) (1+ from)))
      (strict
       (refuse "the cursor is in the middle of a token"))
      (t
       (let* ((container (closed-container place))
              (sequence (place-sequence place))
              (previous (previous-element sequence from))
              (next (next-element sequence from))
              (a (if previous (part-end previous) (content-start container)))
              (b (if next (part-start next) (content-end container)))
              (moved (prefix-and-opening ctx place)))
         (need-prefix-ok place)
         (need-trivia ctx a b)
         (values (if (= a b)
                     (list (insert a (concatenate 'string
                                                  (closer-of container)
                                                  " " moved)))
                     (list (insert a (closer-of container))
                           (insert b moved)))
                 (1+ a)
                 (1+ a)))))))

(define-operation "transpose" (ctx from to)
  "Swap the forms on either side of the cursor."
  (point-only from to)
  (let* ((place (place-at ctx from))
         (previous (previous-element (place-sequence place) from))
         (next (next-element (place-sequence place) from)))
    (need-no-selection-in-atom place)
    (unless (and previous next)
      (refuse "there are not two forms to swap"))
    (need-trivia ctx (part-end previous) (part-start next))
    (values (list (replace-range
                   (part-start previous) (part-end next)
                   (concatenate 'string
                                (part-text ctx next)
                                (subseq (ctx-text ctx) (part-end previous)
                                        (part-start next))
                                (part-text ctx previous))))
            (part-end next)
            (part-end next))))


;;; Deleting

(defun element-ending-at (place p)
  "Return the form beside the cursor of PLACE that ends at P."
  (find p (elements (place-sequence place)) :key #'part-end))

(defun element-starting-at (place p)
  "Return the form beside the cursor of PLACE that starts at P."
  (find p (elements (place-sequence place)) :key #'part-start))

(defun empty-p (ctx part)
  "True when the closed container or string PART holds nothing."
  (and (part-closed part)
       (= (content-start part) (content-end part))
       (blank-p (ctx-text ctx) (content-start part) (content-end part))))

(defun escaped-p (text i start)
  "True when the character of TEXT at I, inside a string that starts at
START, is escaped by a backslash."
  (let ((count 0))
    (loop :for j :from (1- i) :above start
          :while (char= (char text j) #\\)
          :do (incf count))
    (oddp count)))

(define-operation "backward-delete" (ctx from to)
  "Delete the character before the cursor, but not a delimiter that
would leave the text unbalanced: move over it, or delete an empty pair."
  (point-only from to)
  (when (zerop from)
    (refuse "nothing before the cursor"))
  (let* ((text (ctx-text ctx))
         (place (place-at ctx from))
         (strict (place-strict place))
         (char (char text (1- from)))
         (before (element-ending-at place from)))
    (cond
      ((and before (eq (part-kind before) :character))
       (killed (part-start before) from))
      ((and strict (eq (part-kind strict) :string))
       (cond ((= (1- from) (part-start strict))
              (if (empty-p ctx strict)
                  (killed (part-start strict) (part-end strict))
                  (move (part-start strict))))
             ((escaped-p text (1- from) (part-start strict))
              (killed (- from 2) from))
             (t
              (killed (1- from) from))))
      (strict
       (killed (1- from) from))
      ((and (find char ")]") before (container-p before)
            (part-closed before))
       (move (1- from)))
      ((and (find char "([") (place-container place)
            (= from (content-start (place-container place))))
       (let ((container (place-container place)))
         (if (empty-p ctx container)
             (killed (part-start container) (part-end container))
             (move (part-start container)))))
      ((and (char= char #\") before (eq (part-kind before) :string)
            (part-closed before))
       (move (1- from)))
      (t
       (killed (1- from) from)))))

(define-operation "forward-delete" (ctx from to)
  "Delete the character after the cursor, but not a delimiter that
would leave the text unbalanced: move over it, or delete an empty pair."
  (point-only from to)
  (let ((text (ctx-text ctx)))
    (when (>= from (length text))
      (refuse "nothing after the cursor"))
    (let* ((place (place-at ctx from))
           (strict (place-strict place))
           (char (char text from))
           (after (element-starting-at place from))
           (container (place-container place)))
      (cond
        ((and after (eq (part-kind after) :character))
         (killed from (part-end after)))
        ((and strict (eq (part-kind strict) :string))
         (cond ((and (part-closed strict) (= from (1- (part-end strict))))
                (if (empty-p ctx strict)
                    (killed (part-start strict) (part-end strict))
                    (move (1+ from))))
               ((char= char #\\)
                (killed from (min (+ from 2) (content-end strict))))
               (t
                (killed from (1+ from)))))
        (strict
         (killed from (1+ from)))
        ((and (find char "([") after (container-p after)
              (part-closed after))
         (if (empty-p ctx after)
             (killed (part-start after) (part-end after))
             (move (content-start after))))
        ((and (find char ")]") container (part-closed container)
              (= from (content-end container)))
         (if (empty-p ctx container)
             (killed (part-start container) (part-end container))
             (move (1+ from))))
        ((and (char= char #\") after (eq (part-kind after) :string)
              (part-closed after))
         (if (empty-p ctx after)
             (killed (part-start after) (part-end after))
             (move (1+ from))))
        (t
         (killed from (1+ from)))))))
