/* Implementation for NSXMLElement for GNUStep
   Copyright (C) 2008 Free Software Foundation, Inc.

   Written by:  Richard Frith-Macdonald <rfm@gnu.org>
   Created: September 2008

   This file is part of the GNUstep Base Library.

   This library is free software; you can redistribute it and/or
   modify it under the terms of the GNU Lesser General Public
   License as published by the Free Software Foundation; either
   version 3 of the License, or (at your option) any later version.

   This library is distributed in the hope that it will be useful,
   but WITHOUT ANY WARRANTY; without even the implied warranty of
   MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
   Lesser General Public License for more details.

   You should have received a copy of the GNU Lesser General Public
   License along with this library; if not, write to the Free
   Software Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
*/

#import "common.h"

#if defined(HAVE_LIBXML)

#define GSInternal	NSXMLElementInternal

#import "NSXMLPrivate.h"
#import "GSInternal.h"
GS_PRIVATE_INTERNAL(NSXMLElement)

/* The placeholder for prefix declared at node or an ancestor: a namespace
 * with that prefix and no href, which xmlSearchNs() passes over.
 */
static xmlNsPtr
searchPlaceholderNs(xmlNodePtr node, const xmlChar *prefix)
{
  for (; node != NULL && node->type == XML_ELEMENT_NODE; node = node->parent)
    {
      xmlNsPtr	cur;

      for (cur = node->nsDef; cur != NULL; cur = cur->next)
	{
	  if (NULL == cur->href && xmlStrEqual(cur->prefix, prefix))
	    {
	      return cur;
	    }
	}
    }
  return NULL;
}

@implementation NSXMLElement

- (void) dealloc
{
  if (GS_EXISTS_INTERNAL && internal != nil)
    {
      /*
      NSArray *subNodes = [internal->subNodes copy];
      NSEnumerator *enumerator = [subNodes objectEnumerator];
      NSXMLNode *subNode;

      while ((subNode = [enumerator nextObject]) != nil)
        {
          if ([subNode kind] == NSXMLNamespaceKind)
            {
              [self removeNamespaceForPrefix: [subNode name]];
            }
        }
      */
    }

  DEALLOC
}

- (void) _createInternal
{
  GS_CREATE_INTERNAL(NSXMLElement);
}

- (id) init
{
  return [self initWithKind: NSXMLElementKind options: 0];
}

- (id) initWithKind: (NSXMLNodeKind)theKind options: (NSUInteger)theOptions
{
  if (NSXMLElementKind == theKind)
    {
      return [super initWithKind: theKind options: theOptions];
    }
  else
    {
      RELEASE(self);
      /* This cast is here to keep clang quite that expects an init* method to 
       * return an object of the same class, which is not true here.
       */
      return (NSXMLElement*)[[NSXMLNode alloc] initWithKind: theKind
                                                    options: theOptions];
    }
}

- (id) initWithName: (NSString*)name
{
  return [self initWithName: name URI: nil];
}

- (id) initWithName: (NSString*)name URI: (NSString*)URI
{
  if ((self = [self initWithKind: NSXMLElementKind]) != nil)
    {
      [self setName: name];
      // Without this check this could unset a namespace set via the name
      if (URI != nil)
        {
          [self setURI: URI];
        }
    }
  return self;
}

- (id) initWithName: (NSString*)name stringValue: (NSString*)string
{
  if ((self = [self initWithName: name URI: nil]) != nil)
    {
      NSXMLNode *t;

      t = [[NSXMLNode alloc] initWithKind: NSXMLTextKind];
      [t setStringValue: string];
      [self addChild: t];
      RELEASE(t);
    }
  return self;
}

- (id) initWithXMLString: (NSString*)string 
		   error: (NSError**)error
{
  NSXMLDocument	*tempDoc;

  tempDoc = [[NSXMLDocument alloc] initWithXMLString: string
					     options: 0
					       error: error];
  if (tempDoc)
    {
      RELEASE(self);
      self = RETAIN([tempDoc rootElement]);
      [self detach]; // detach from document.
      RELEASE(tempDoc);
    }

  return self;
}

- (id) objectValue
{
  if (internal->objectValue == nil)
    {
      return @"";
    }
  return internal->objectValue;
}

- (NSArray*) elementsForName: (NSString*)name
{
  NSString *prefix = [[self class] prefixForName: name];

  if ((nil != prefix) && [prefix length] > 0)
    {
      NSXMLNode *ns = [self namespaceForPrefix: prefix];

      if (nil != ns)
        {
          NSString *localName = [[self class] localNameForName: name];

          // Namespace nodes have the URI as their stringValue
          return [self elementsForLocalName: localName URI: [ns stringValue]];
        }
    }

    {
      NSMutableArray *results = [NSMutableArray arrayWithCapacity: 10];
      xmlNodePtr cur = NULL;
      const xmlChar *xmlName = XMLSTRING(name);
      xmlNsPtr defaultNS = NULL;
      xmlNsPtr ns;

      /* Find the default namespace (empty or NULL prefix)
       * of this parent element
       */
      for (ns = internal->node.node->nsDef; ns != NULL; ns = ns->next)
        {
          if (ns->prefix == NULL
	    || xmlStrcmp(ns->prefix, (const xmlChar*)"") == 0)
            {
              defaultNS = ns;
              break;
            }
        }

      for (cur = internal->node.node->children; cur != NULL; cur = cur->next)
        {
          if (cur->type == XML_ELEMENT_NODE)
            {
              if (xmlStrcmp(xmlName, cur->name) == 0)
                {
                  // Match elements with no namespace
                  if (cur->ns == NULL)
                    {
                      NSXMLNode *theNode = [NSXMLNode _objectForNode: cur];
                      [results addObject: theNode];
                    }
                  // Match elements in the default namespace if one exists
                  else if (defaultNS != NULL && cur->ns->href != NULL
		    && xmlStrcmp(cur->ns->href, defaultNS->href) == 0)
                    {
                      NSXMLNode *theNode = [NSXMLNode _objectForNode: cur];
                      [results addObject: theNode];
                    }
                }
            }
        }

      return results;
    }
}

- (NSArray*) elementsForLocalName: (NSString*)localName URI: (NSString*)URI
{
  NSMutableArray *results = [NSMutableArray arrayWithCapacity: 10];
  xmlNodePtr	cur = NULL;
  const xmlChar *href = XMLSTRING(URI);
  const xmlChar *xmlName = XMLSTRING(localName);
  xmlNsPtr	parentNS;

  parentNS = xmlSearchNsByHref(
    internal->node.node->doc, internal->node.node, href);
  for (cur = internal->node.node->children; cur != NULL; cur = cur->next)
    {
      if (cur->type == XML_ELEMENT_NODE)
        {
          if (xmlStrcmp(xmlName, cur->name) == 0)
            {
              xmlNsPtr childNS = parentNS;

              if (cur->nsDef != NULL)
                {
                  childNS = xmlSearchNsByHref(
		    internal->node.node->doc, cur, href);
                }

              
              if (((childNS != NULL)
		&& ((cur->ns == childNS)
		  || ((cur->ns == NULL)
		    && (childNS->prefix == NULL
                      || xmlStrcmp(childNS->prefix, (const xmlChar*)"") == 0))))
		|| ((cur->ns != NULL) && (xmlStrcmp(cur->ns->href, href) == 0)))
                {
                  NSXMLNode *theNode = [NSXMLNode _objectForNode: cur];
                  [results addObject: theNode];
                }
            }
        }
    }
  
  return results;
}

- (void) addAttribute: (NSXMLNode*)attribute
{
  xmlNodePtr	theNode = internal->node.node;
  xmlAttrPtr	attr = (xmlAttrPtr)[attribute _node];
  xmlAttrPtr	oldAttr;
  xmlDocPtr	own = NULL;
  NSString	*aName;

  if (nil != [attribute parent])
    {
      [NSException raise: NSInternalInconsistencyException
		  format: @"Tried to add attribute to multiple parents."];
    }

  aName = [attribute name];

  if ([aName hasPrefix: @"xmlns:"] && [aName length] > 6)
    {
      NSXMLNode *ns;

      ns = [NSXMLNode namespaceWithName: [aName substringFromIndex: 6]
			    stringValue: [attribute stringValue]];
      [self addNamespace: ns];
      return;
    }

  if (attr->ns != NULL)
    {
      xmlNsPtr	ns = attr->ns;
      xmlDocPtr	tmp = attr->doc;
      BOOL 	resolved = NO;
    
      if (ns->href == NULL)
        {
          xmlNsPtr newNs = xmlSearchNs(theNode->doc, theNode, ns->prefix);
          
          if (NULL == newNs)
            {
              newNs = searchPlaceholderNs(theNode, ns->prefix);
            }
          if (newNs != NULL)
            {
              ns = newNs;
              attr->ns = ns;
              resolved = YES;
            }
        }
      else //if (ns->prefix == NULL)
        {
          xmlNsPtr newNs = xmlSearchNsByHref(theNode->doc, theNode, ns->href);
          
          if (newNs != NULL)
            {
              ns = newNs;
              attr->ns = ns;
              resolved = YES;
            }
        }
      
      if (!resolved && (tmp != NULL))
        {
          xmlNsPtr cur = tmp->oldNs;
          xmlNsPtr last = NULL;
          xmlNsPtr oldNs1;

          // Need to transfer the namespace to the new tree
          // Unlink in old
          while (cur)
            {
              if (cur == ns)
                {
                  if (last == NULL)
                    {
                      tmp->oldNs = NULL;
                    }
                  else
                    {
                      last->next = cur->next;
                    }
                  cur->next = NULL;
                  break;
                }
              last = cur;
              cur = cur->next;
            }

          // Insert in new
          ensure_oldNs(theNode);
          oldNs1 = theNode->doc->oldNs;
          while (oldNs1)
            {
              if (oldNs1->next == NULL)
                {
                  oldNs1->next = cur;
                  break;
                }
              oldNs1 = oldNs1->next;
            }
        }

#if LIBXML_VERSION >= 20620
      /* Adoption finds a namespace by its href, so it would declare a
       * placeholder that is already in scope again, under a made-up
       * prefix.  Such a one is kept out of the adoption.
       */
      if (resolved && NULL == ns->href)
        {
          attr->ns = NULL;
        }
      if (xmlDOMWrapAdoptNode(NULL, attr->doc, (xmlNodePtr)attr,
        theNode->doc, theNode, 0) != 0)
        {
          /* The failed adoption set attr->doc but left the value nodes.  */
          attr->doc = tmp;
          xmlSetTreeDoc((xmlNodePtr)attr, theNode->doc);
        }
      if (resolved && NULL == ns->href)
        {
          attr->ns = ns;
        }
#else
      xmlSetTreeDoc((xmlNodePtr)attr, theNode->doc);
#endif
      if (tmp == GSIVar(attribute, detached))
        {
          GSIVar(attribute, detached) = 0;
        }
      xmlFreeDoc(tmp);

      oldAttr = xmlHasNsProp(theNode, attr->name, ns->href);
    }
  else
    {
      if (attr->doc != NULL && attr->doc == GSIVar(attribute, detached))
        {
          own = attr->doc;
        }
      oldAttr = xmlHasProp(theNode, attr->name);
    }

  if (NULL != oldAttr)
    {
      /*
       * As per Cocoa documentation, we only add the attribute if it's not
       * already set. xmlHasProp() also looks at the DTD for default attributes
       * and we need  to make sure that we only bail out here on #FIXED
       * attributes.
       */

      // Do not replace plain attributes.
      if (XML_ATTRIBUTE_NODE == oldAttr->type)
	{
	  return;
	}
      else if (XML_ATTRIBUTE_DECL == oldAttr->type)
	{
	  // If the attribute is from a DTD, do not replace it if it's #FIXED
	  xmlAttributePtr attrDecl = (xmlAttributePtr)oldAttr;
	  if (XML_ATTRIBUTE_FIXED == attrDecl->def)
	    {
	      return;
	    }
	}
    }
  xmlAddChild(theNode, (xmlNodePtr)attr);
  if (own != NULL && own != attr->doc)
    {
      GSIVar(attribute, detached) = 0;
      xmlFreeDoc(own);
    }
  [self _addSubNode: attribute];
}

- (void) removeAttributeForName: (NSString*)name
{
  NSXMLNode *attrNode = [self attributeForName: name];

  [attrNode detach];
}

- (void) setAttributes: (NSArray*)attributes
{
  NSEnumerator	*enumerator = [attributes objectEnumerator];
  NSArray	*currentAttributes = [self attributes]; 
  NSXMLNode	*attribute;
  int 		index;

  // Remove all previous attributes
  for (index = [currentAttributes count]-1; index >= 0; index--)
    {
      NSXMLNode	*attrNode = [currentAttributes objectAtIndex: index];
      NSString	*name = [attrNode name];

      [self removeAttributeForName: name];
    }

  while ((attribute = [enumerator nextObject]) != nil)
    {
      [self addAttribute: attribute];
    }
}

- (void) setAttributesAsDictionary: (NSDictionary*)attributes
{
  [self setAttributesWithDictionary: attributes];
}

- (void) setAttributesWithDictionary: (NSDictionary*)attributes
{
  NSEnumerator	*en = [attributes keyEnumerator];
  NSString	*key;
  NSArray	*currentAttributes = [self attributes]; 
  int 		index;

  // Remove all previous attributes
  for (index = [currentAttributes count]-1; index >= 0; index--)
    {
      NSXMLNode	*attrNode = [currentAttributes objectAtIndex: index];
      NSString	*name = [attrNode name];

      [self removeAttributeForName: name];
    }

  while ((key = [en nextObject]) != nil)
    {
      id	value = [attributes objectForKey: key];
      NSString	*val = [value isKindOfClass: [NSString class]]
	? (NSString*)value : [value stringValue];
      NSXMLNode	*attribute = [NSXMLNode attributeWithName: key
					      stringValue: val];
      [self addAttribute: attribute];
    }
}

- (NSArray*) attributes
{
  NSMutableArray	*attributes = [NSMutableArray array];
  xmlNodePtr 		theNode = internal->node.node;
  xmlAttrPtr 		attributeNode = theNode->properties;

  while (attributeNode)
    {
      NSXMLNode *attribute;

      attribute = [NSXMLNode _objectForNode: (xmlNodePtr)attributeNode];
      [attributes addObject: attribute];
      attributeNode = attributeNode->next;
    }
  return attributes;
}

- (NSXMLNode*) attributeForName: (NSString*)name
{
  NSString *prefix = [[self class] prefixForName: name];

  if ((nil != prefix) && [prefix length] > 0)
    {
      NSXMLNode *ns = [self namespaceForPrefix: prefix];
      NSString *localName = [[self class] localNameForName: name];
      xmlAttrPtr attribute;

      if (nil != ns)
        {
          // Namespace nodes have the URI as their stringValue
          return [self attributeForLocalName: localName URI: [ns stringValue]];
        }
      /* Out of a tree, its namespace may be declared nowhere in scope. */
      for (attribute = internal->node.node->properties; attribute != NULL;
        attribute = attribute->next)
        {
          if (attribute->ns != NULL
            && xmlStrEqual(attribute->ns->prefix, XMLSTRING(prefix))
            && xmlStrEqual(attribute->name, XMLSTRING(localName)))
            {
              return [NSXMLNode _objectForNode: (xmlNodePtr)attribute];
            }
        }
    }

  {
    NSXMLNode *result = nil;
    xmlNodePtr theNode = internal->node.node;
    xmlAttrPtr attributeNode = xmlHasProp(theNode, XMLSTRING(name));
    
    if (NULL != attributeNode)
      {
        result = [NSXMLNode _objectForNode: (xmlNodePtr)attributeNode];
      }
    
    return result;
  }
}

- (NSXMLNode*) attributeForLocalName: (NSString*)localName
                                 URI: (NSString*)URI
{
  NSXMLNode *result = nil;
  xmlNodePtr theNode = internal->node.node;
  xmlAttrPtr attributeNode = xmlHasNsProp(theNode, XMLSTRING(localName),
                                          XMLSTRING(URI));
  
  if (NULL != attributeNode)
    {
      result = [NSXMLNode _objectForNode: (xmlNodePtr)attributeNode];
    }
    
  return result;
}

- (void) addNamespace: (NSXMLNode*)aNamespace
{
  xmlNsPtr		ns = xmlCopyNamespace((xmlNsPtr)[aNamespace _node]);
  xmlNodePtr 		theNode = internal->node.node;
  const xmlChar 	*prefix = ns->prefix;

  if (theNode->nsDef == NULL)
    {
      theNode->nsDef = ns;
    }
  else
    {
      xmlNsPtr cur = theNode->nsDef;
      xmlNsPtr last = NULL;
      
      while (cur != NULL)
        {
          if (xmlStrEqual(prefix, cur->prefix))
            {
              break;
            }
          if (cur->next == NULL)
            {
              cur->next = ns;
              return;
            }
          last = cur;
	  cur = cur->next;
	}

      // Found the same prefix
      if (cur->href == NULL)
        {
          // This was a fake namespace we added
          if (theNode->ns == cur)
            {
              theNode->ns = ns;
            }
          if (last == NULL)
            {
              theNode->nsDef = ns;
            }
          else
            {
              last->next = ns;
            }
          ns->next = cur->next;
          cur->next = NULL;
        }
      else
        {
          xmlFreeNs(ns);
          ns = cur;
          prefix = ns->prefix;
        }
    }

  // Are we setting a default namespace?
  if ((theNode->ns == NULL)
    && (prefix == NULL || xmlStrcmp(prefix, (const xmlChar*)"") == 0))
    {
      theNode->ns = ns;
    }

  // Need to replace fake namespaces in subnodes
  cleanup_namespaces(theNode, ns);
}

/* The declaration in scope above node, else a placeholder in the document. */
static xmlNsPtr
replacement_ns(xmlNodePtr node, xmlNsPtr ns)
{
  xmlNsPtr      found;

  found = xmlSearchNs(node->doc, node->parent, ns->prefix);
  if (found != NULL && xmlStrEqual(found->href, ns->href))
    {
      return found;
    }
  if (node->doc == NULL || xmlSearchNs(node->doc, node, (const xmlChar *)"xml") == NULL)
    {
      return NULL;
    }
  for (found = node->doc->oldNs; found != NULL; found = found->next)
    {
      if (xmlStrEqual(found->prefix, ns->prefix) && xmlStrEqual(found->href, ns->href))
        {
          return found;
        }
    }
  found = xmlNewNs(NULL, ns->href, ns->prefix);
  found->next = node->doc->oldNs->next;
  node->doc->oldNs->next = found;
  return found;
}

/* Point the tree's users of one namespace at another. */
static void
rebind_ns(xmlNodePtr node, xmlNsPtr from, xmlNsPtr to)
{
  if ((node->type == XML_ELEMENT_NODE || node->type == XML_ATTRIBUTE_NODE) && node->ns == from)
    {
      node->ns = to;
    }
  if (node->type == XML_ELEMENT_NODE)
    {
      xmlNodePtr        child;

      for (child = (xmlNodePtr)node->properties; child != NULL; child = child->next)
        {
          rebind_ns(child, from, to);
        }
      for (child = node->children; child != NULL; child = child->next)
        {
          rebind_ns(child, from, to);
        }
    }
}

- (void) removeNamespaceForPrefix: (NSString*)name
{
  xmlNodePtr theNode = internal->node.node;

  if (theNode->nsDef != NULL)
    {
      xmlNsPtr cur = theNode->nsDef;
      xmlNsPtr last = NULL;
      const xmlChar *prefix = XMLSTRING(name);
      
      while (cur != NULL)
        {
          if ((cur->prefix != NULL) && 
              (xmlStrcmp(prefix, cur->prefix) == 0))
            {
              if (last == NULL)
                {
                  internal->node.node->nsDef = cur->next;
                }
              else
                {
                  last->next = cur->next;
                }
              cur->next = NULL;
              rebind_ns(theNode, cur, replacement_ns(theNode, cur));
              xmlFreeNs(cur);
              return;
            }
          last = cur;
	  cur = cur->next;
	}
    }
}

- (void) setNamespaces: (NSArray*)namespaces
{
  NSEnumerator *en = [namespaces objectEnumerator];
  NSXMLNode *namespace = nil;
  xmlNodePtr theNode = internal->node.node;
  xmlNsPtr old = theNode->nsDef;

  theNode->nsDef = NULL;

  // Add new ones
  while ((namespace = (NSXMLNode *)[en nextObject]) != nil)
    {
      [self addNamespace: namespace];
    }

  // Remove old namespaces, once nothing points at them
  while (old != NULL)
    {
      xmlNsPtr next = old->next;
      xmlNsPtr to;

      old->next = NULL;
      for (to = theNode->nsDef; to != NULL; to = to->next)
        {
          if (xmlStrEqual(to->prefix, old->prefix) && xmlStrEqual(to->href, old->href))
            {
              break;
            }
        }
      rebind_ns(theNode, old, to != NULL ? to : replacement_ns(theNode, old));
      xmlFreeNs(old);
      old = next;
    }
}

- (NSArray*) namespaces
{
  // FIXME: Should we use xmlGetNsList()?
  NSMutableArray *result = nil;
  xmlNsPtr ns = internal->node.node->nsDef;

  if (ns)
    {
      xmlNsPtr cur = NULL;

      result = [NSMutableArray array];
      for (cur = ns; cur != NULL; cur = cur->next)
	{
	  [result addObject: [NSXMLNode _objectForNode:
                                          (xmlNodePtr)xmlCopyNamespace(cur)]];
	}
    }

  return result;
}

- (NSXMLNode*) namespaceForPrefix: (NSString*)name
{
  if (name != nil)
    {
      const xmlChar *prefix = XMLSTRING(name);
      xmlNodePtr theNode = internal->node.node;
      xmlNsPtr ns;
      
      ns = xmlSearchNs(theNode->doc, theNode, prefix);
      if ((ns == NULL) && ([name length] == 0))
        {
          prefix = NULL;
          ns = xmlSearchNs(theNode->doc, theNode, prefix);
        }

      if (ns != NULL)
        {
          return [NSXMLNode _objectForNode: (xmlNodePtr)xmlCopyNamespace(ns)];
        }
    }

  return nil;
}

- (NSXMLNode*) resolveNamespaceForName: (NSString*)name
{
  NSString *prefix = [[self class] prefixForName: name];

  // Return the default namespace for an empty prefix
  if (nil != prefix)
    {
      return [self namespaceForPrefix: prefix];
    }

  return nil;
}

- (NSString*) resolvePrefixForNamespaceURI: (NSString*)namespaceURI
{
  const xmlChar *uri = XMLSTRING(namespaceURI);
  xmlNsPtr ns = xmlSearchNsByHref(internal->node.node->doc, internal->node.node, uri);

  if (ns)
    {
      return StringFromXMLStringPtr(ns->prefix);
    }

  return nil;
}

- (void) insertChild: (NSXMLNode*)child atIndex: (NSUInteger)index
{
  NSXMLNodeKind	theKind = [child kind];
  NSUInteger childCount = [self childCount];

  // Check to make sure this is a valid addition...
  NSAssert(nil != child, NSInvalidArgumentException);
  NSAssert(index <= childCount, NSInvalidArgumentException);
  NSAssert(NSXMLAttributeKind != theKind, NSInvalidArgumentException);
  NSAssert(NSXMLDTDKind != theKind, NSInvalidArgumentException);
  NSAssert(NSXMLDocumentKind != theKind, NSInvalidArgumentException);
  NSAssert(NSXMLElementDeclarationKind != theKind, NSInvalidArgumentException);
  NSAssert(NSXMLEntityDeclarationKind != theKind, NSInvalidArgumentException);
  NSAssert(NSXMLInvalidKind != theKind, NSInvalidArgumentException);
  NSAssert(NSXMLNamespaceKind != theKind, NSInvalidArgumentException);
  NSAssert(NSXMLNotationDeclarationKind != theKind, NSInvalidArgumentException);

/* On OSX we get NSInternalInconsistencyException if we try to add an element
 * which is already a child of some other parent.  So presumably we shouldn't
 * be auto-removing...
 * 
 *  if (nil != [child parent])
 *    {
 *      [child detach];
 *    }
 */
  NSAssert(nil == [child parent], NSInternalInconsistencyException);

  [self _insertChild: child atIndex: index];
}

- (void) insertChildren: (NSArray*)children atIndex: (NSUInteger)index
{
  NSEnumerator	*enumerator = [children objectEnumerator];
  NSXMLNode	*child;

  while ((child = [enumerator nextObject]) != nil)
    {
      [self insertChild: child atIndex: index++];
    }
}

- (void) removeChildAtIndex: (NSUInteger)index
{
  NSXMLNode *child;

  if (index >= [self childCount])
    {
      [NSException raise: NSRangeException
                  format: @"index too large"];
    }

  child = [self childAtIndex: index];
  [child detach];
}

- (void) setChildren: (NSArray*)children
{
  NSUInteger count = [self childCount];

  while (count-- > 0)
    {
      [self removeChildAtIndex: count];
    }

  [self insertChildren: children atIndex: 0];
}

- (void) addChild: (NSXMLNode*)child
{
  [self insertChild: child atIndex: [self childCount]];
}

- (void) replaceChildAtIndex: (NSUInteger)index withNode: (NSXMLNode*)theNode
{
  [self insertChild: theNode atIndex: index];
  [self removeChildAtIndex: index + 1];
}

/* Text nodes added by NSXMLNode are given a unique name string so that
 * libxml2 does not merge them behind our back, but xmlTextMerge() only merges
 * nodes whose names are the same pointer.  So give the nodes the shared
 * constant name for the merge, and make the survivor's name unique again.
 */
static void
useSharedTextName(xmlNodePtr node)
{
  if (node->name != xmlStringText && node->name != xmlStringTextNoenc)
    {
      xmlFree((xmlChar*)node->name);
      node->name = xmlStringText;
    }
}

static void
joinTextNodes(xmlNodePtr nodeA, xmlNodePtr nodeB, NSMutableArray *nodesToDelete)
{
  NSXMLNode *objA = (nodeA->_private);
  NSXMLNode *objB = (nodeB->_private);

  if (nodeA->type != XML_TEXT_NODE || nodeB->type != XML_TEXT_NODE)
    {
      return;	// xmlTextMerge() can't merge CDATA, so leave both as they are
    }

  useSharedTextName(nodeA);
  useSharedTextName(nodeB);
  xmlTextMerge(nodeA, nodeB); // merge nodeB into nodeA
  nodeA->name = xmlStrdup((const xmlChar*)"text");

  if (objA != nil) // objA gets the merged node
    {
      if (objB != nil) // objB is now invalid
	{
	  /* set it to be invalid and make sure it's not
	   * pointing to a freed node
	   */
	  [objB _invalidate];
	  [nodesToDelete addObject: objB];
	}
    }
  else if (objB != nil) // there is no objA -- objB gets the merged node
    {
      [objB _setNode: nodeA]; // nodeA is the remaining (merged) node
    }
}

- (void) normalizeAdjacentTextNodesPreservingCDATA: (BOOL)preserve
{
  NSEnumerator		*subEnum = [internal->subNodes objectEnumerator];
  NSXMLNode		*subNode = nil;
  NSMutableArray	*nodesToDelete = [NSMutableArray array];

  while ((subNode = [subEnum nextObject]))
    {
      xmlNodePtr theNode = [subNode _node];
      xmlNodePtr prev;
      xmlNodePtr next;

      if (NULL == theNode)
	{
	  /* This node was merged into a neighbour earlier in this pass
	   * and invalidated; it's only removed from subNodes afterwards.
	   */
	  continue;
	}
      prev = theNode->prev;
      next = theNode->next;

      if (theNode->type == XML_ELEMENT_NODE)
	{
	  [(NSXMLElement *)subNode
	    normalizeAdjacentTextNodesPreservingCDATA: preserve];
	}
      else if (theNode->type == XML_TEXT_NODE
	|| (theNode->type == XML_CDATA_SECTION_NODE && !preserve))
	{
	  if (next && (next->type == XML_TEXT_NODE
	    || (next->type == XML_CDATA_SECTION_NODE && !preserve)))
	    {
	      //combine node & node->next
	      joinTextNodes(theNode, theNode->next, nodesToDelete);
	    }
	  if (prev && (prev->type == XML_TEXT_NODE
	    || (prev->type == XML_CDATA_SECTION_NODE && !preserve)))
	    {
	      /* combine node->prev & node
	       * join the text of both nodes
	       * assign the joined text to the earlier of the two
	       * nodes that has an ObjC object
	       * unlink the other node
	       * delete the other node's object (maybe add it to a
	       * list of nodes to delete when we're done? --
	       * or just set its node to null, and then remove it
	       * from our subNodes when we're done iterating it)
	       * (or maybe we need to turn it into an NSInvalidNode too??)
	       */
	      joinTextNodes(theNode->prev, theNode, nodesToDelete);
	    }

	}
    }
  if ([nodesToDelete count] > 0)
    {
      subEnum = [nodesToDelete objectEnumerator];
      while ((subNode = [subEnum nextObject]))
	{
	  [self _removeSubNode: subNode];
	}
    }
}

@end

#endif	/* HAVE_LIBXML */
